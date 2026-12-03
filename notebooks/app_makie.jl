using GLMakie
using Colors
using NativeFileDialog

if !isdefined(@__MODULE__, :PuzzleEngine)
    include("PuzzleEngine.jl")
end

# Palette moderne (thème sombre)
const BG_DARK      = RGBf(0.08, 0.09, 0.12)
const PANEL_DARK   = RGBf(0.13, 0.15, 0.20)
const ACCENT_BLUE  = RGBf(0.24, 0.56, 0.96)
const ACCENT_GOLD  = RGBf(0.98, 0.78, 0.22)
const ACCENT_GREEN = RGBf(0.20, 0.78, 0.48)
const TEXT_LIGHT   = RGBf(0.94, 0.95, 0.98)
const TEXT_MUTED   = RGBf(0.62, 0.66, 0.74)

function launch_puzzle_app()
    # État initial avec une image de démonstration
    current_img = Ref(PuzzleEngine.generate_demo_image())
    n_pieces    = Ref(16)
    state       = Ref(PuzzleEngine.build_puzzle(current_img[], n_pieces[]))
    selected    = Ref{Union{Nothing, Int}}(nothing)
    preview_on  = Ref(false)

    # Fenêtre principale
    fig = Figure(size = (1120, 780), backgroundcolor = BG_DARK)

    # --- Barre supérieure (Header + Contrôles) ---
    header = fig[1, 1] = GridLayout(tellwidth = false)

    Label(header[1, 1], "Julia Puzzle Studio",
        fontsize = 22, font = :bold, color = TEXT_LIGHT, padding = (0, 20, 0, 0))

    btn_load = Button(header[1, 2],
        label = "Choisir une image",
        buttoncolor = ACCENT_BLUE, buttoncolor_hover = RGBf(0.32, 0.63, 1.0),
        labelcolor = TEXT_LIGHT, fontsize = 14, padding = (14, 14, 8, 8))

    Label(header[1, 3], "Pièces :", fontsize = 14, color = TEXT_MUTED, padding = (16, 4, 0, 0))

    menu_pieces = Menu(header[1, 4],
        options = [
            ("4 pièces (2×2)", 4),
            ("16 pièces (4×4)", 16),
            ("32 pièces (8×4)", 32),
            ("100 pièces (10×10)", 100),
        ],
        default = "16 pièces (4×4)",
        cell_color_inactive_even = PANEL_DARK,
        cell_color_inactive_odd  = PANEL_DARK,
        cell_color_hover         = ACCENT_BLUE,
        textcolor = TEXT_LIGHT,
        fontsize = 14, width = 175)

    btn_shuffle = Button(header[1, 5],
        label = "Mélanger",
        buttoncolor = PANEL_DARK, buttoncolor_hover = RGBf(0.20, 0.23, 0.30),
        labelcolor = TEXT_LIGHT, fontsize = 14, padding = (14, 14, 8, 8))

    btn_preview = Button(header[1, 6],
        label = "Aperçu : OFF",
        buttoncolor = PANEL_DARK, buttoncolor_hover = RGBf(0.20, 0.23, 0.30),
        labelcolor = TEXT_LIGHT, fontsize = 14, padding = (14, 14, 8, 8))

    # --- Zone du plateau de puzzle ---
    ax = Axis(fig[2, 1],
        aspect = DataAspect(),
        backgroundcolor = BG_DARK)
    hidedecorations!(ax)
    hidespines!(ax)
    deregister_interaction!(ax, :rectanglezoom)
    deregister_interaction!(ax, :scrollzoom)
    deregister_interaction!(ax, :dragpan)

    # Observables pour le rendu réactif
    board_obs    = Observable(PuzzleEngine.render_board(state[]))
    xrange_obs   = Observable(0.0 .. Float64(state[].cols))
    yrange_obs   = Observable(0.0 .. Float64(state[].rows))
    grid_obs     = Observable(Point2f[])
    select_obs   = Observable(Point2f[])
    status_obs   = Observable("")
    status_color = Observable(TEXT_MUTED)

    image!(ax, xrange_obs, yrange_obs, board_obs; interpolate = false)
    linesegments!(ax, grid_obs; color = RGBAf(0.05, 0.06, 0.08, 0.85), linewidth = 2.0)
    lines!(ax, select_obs; color = ACCENT_GOLD, linewidth = 4.0)

    # --- Barre de statut en bas ---
    Label(fig[3, 1], status_obs,
        fontsize = 15, font = :bold, color = status_color, padding = (0, 0, 6, 6))

    rowsize!(fig.layout, 1, Auto())
    rowsize!(fig.layout, 2, Relative(0.84))
    rowsize!(fig.layout, 3, Auto())

    # --- Fonctions de mise à jour de l'UI ---
    function update_grid_lines!()
        st = state[]
        pts = Point2f[]
        if !preview_on[]
            for c in 0:st.cols
                push!(pts, Point2f(c, 0), Point2f(c, st.rows))
            end
            for r in 0:st.rows
                push!(pts, Point2f(0, r), Point2f(st.cols, r))
            end
        end
        grid_obs[] = pts
    end

    function update_selection_box!()
        idx = selected[]
        if idx === nothing || preview_on[]
            select_obs[] = Point2f[]
            return
        end
        st = state[]
        r = div(idx - 1, st.cols) + 1
        c = mod(idx - 1, st.cols) + 1
        pad = 0.03
        select_obs[] = Point2f[
            Point2f(c - 1 + pad, r - 1 + pad),
            Point2f(c - pad,     r - 1 + pad),
            Point2f(c - pad,     r - pad),
            Point2f(c - 1 + pad, r - pad),
            Point2f(c - 1 + pad, r - 1 + pad)
        ]
    end

    function refresh_ui!(; reset_limits::Bool=false)
        st = state[]
        xrange_obs[] = 0.0 .. Float64(st.cols)
        yrange_obs[] = 0.0 .. Float64(st.rows)
        board_obs[]  = PuzzleEngine.render_board(st; preview = preview_on[])
        update_grid_lines!()
        update_selection_box!()

        if reset_limits
            limits!(ax, -0.05, st.cols + 0.05, -0.05, st.rows + 0.05)
        end

        correct = PuzzleEngine.count_correct_pieces(st)
        total   = length(st.order)
        if preview_on[]
            status_obs[]   = "Mode aperçu actif — désactivez-le pour continuer à jouer"
            status_color[] = ACCENT_BLUE
        elseif PuzzleEngine.is_solved(st)
            status_obs[]   = "Bravo ! Puzzle résolu en $(st.moves) coups !"
            status_color[] = ACCENT_GREEN
        else
            status_obs[]   = "Coups : $(st.moves)   |   Pièces bien placées : $correct / $total   |   Cliquez sur 2 pièces pour les échanger"
            status_color[] = TEXT_MUTED
        end
    end

    # --- Événements ---

    # 1. Sélection d'image sur l'ordinateur
    on(btn_load.clicks) do _
        path = pick_file(; filterlist = "png,jpg,jpeg,bmp,webp")
        if !isempty(path) && isfile(path)
            try
                current_img[] = PuzzleEngine.load_image_for_makie(path)
                state[]       = PuzzleEngine.build_puzzle(current_img[], n_pieces[])
                selected[]    = nothing
                preview_on[]  = false
                btn_preview.label[] = "Aperçu : OFF"
                refresh_ui!(reset_limits = true)
            catch err
                status_obs[]   = "Erreur lors du chargement de l'image : $(sprint(showerror, err))"
                status_color[] = RGBf(0.95, 0.35, 0.35)
            end
        end
    end

    # 2. Changement du nombre de pièces (4, 16, 32, 100)
    on(menu_pieces.selection) do val
        val === nothing && return
        n_pieces[]   = val
        state[]      = PuzzleEngine.build_puzzle(current_img[], n_pieces[])
        selected[]   = nothing
        preview_on[] = false
        btn_preview.label[] = "Aperçu : OFF"
        refresh_ui!(reset_limits = true)
    end

    # 3. Mélanger
    on(btn_shuffle.clicks) do _
        PuzzleEngine.shuffle_puzzle!(state[])
        selected[]   = nothing
        preview_on[] = false
        btn_preview.label[] = "Aperçu : OFF"
        refresh_ui!()
    end

    # 4. Mode Aperçu
    on(btn_preview.clicks) do _
        preview_on[] = !preview_on[]
        btn_preview.label[] = preview_on[] ? "Aperçu : ON" : "Aperçu : OFF"
        refresh_ui!()
    end

    # 5. Clic sur les pièces pour les échanger
    on(events(fig).mousebutton) do event
        if event.button == Mouse.left && event.action == Mouse.press
            preview_on[] && return
            is_mouseinside(ax.scene) || return

            mp = mouseposition(ax.scene)
            st = state[]
            c = floor(Int, mp[1]) + 1
            r = floor(Int, mp[2]) + 1

            if 1 <= c <= st.cols && 1 <= r <= st.rows
                idx = (r - 1) * st.cols + c
                if selected[] === nothing
                    selected[] = idx
                elseif selected[] == idx
                    selected[] = nothing
                else
                    PuzzleEngine.swap_pieces!(st, selected[], idx)
                    selected[] = nothing
                end
                refresh_ui!()
            end
        end
    end

    # Affichage initial
    refresh_ui!(reset_limits = true)
    display(fig)
    return fig
end

launch_puzzle_app()