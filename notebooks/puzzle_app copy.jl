try; import KaimonSlate; catch; error("This is a Kaimon Slate notebook — running it as plain Julia needs the KaimonSlate runtime in this environment. Add it with `import Pkg; Pkg.add(\"KaimonSlate\")`, or open it in Kaimon Slate."); end; KaimonSlate.standalone!(@__MODULE__; dir=@__DIR__)

#%% md id=500b5c collapsed
@md"""
==============================================================================
Application Puzzle Interactif pour KaimonSlate.jl + CairoMakie.jl
Fonctionnalités :
  - Sélecteur d'image intégré (clic ou glisser-déposer depuis l'ordinateur)
  - Découpage dynamique en 4, 16, 32 ou 100 pièces (adaptation auto portrait/paysage)
  - Vraies formes de pièces de puzzle emboîtables (courbes de Bézier)
  - Version 1 : Studio interactif (Drag & Drop fluide, magnétisme, chrono)
  - Version 2 : Rendu réactif 100 % Julia avec CairoMakie.jl et @bind
==============================================================================
"""

#%% code id=219851 collapsed
# --- Cellule 1 : Configuration métier côté Julia ------------------------------
using CairoMakie
using Colors
using FixedPointNumbers
using Random
using FileIO

CairoMakie.activate!()

const PUZZLE_DIFFICULTIES = [
    (pieces = 4,   label = "4 pièces",   desc = "2 × 2 • Rapide"),
    (pieces = 16,  label = "16 pièces",  desc = "4 × 4 • Classique"),
    (pieces = 32,  label = "32 pièces",  desc = "8 × 4 • Intermédiaire"),
    (pieces = 100, label = "100 pièces", desc = "10 × 10 • Expert"),
]

"""
    grid_dimensions(n_pieces::Int; landscape::Bool=true) -> NamedTuple

Retourne `(cols, rows)` pour un nombre de pièces donné, en adaptant
l'orientation pour le mode 32 pièces selon le format de la photo.
"""
function grid_dimensions(n_pieces::Int; landscape::Bool = true)
    if n_pieces == 4
        return (cols = 2, rows = 2)
    elseif n_pieces == 16
        return (cols = 4, rows = 4)
    elseif n_pieces == 32
        return landscape ? (cols = 8, rows = 4) : (cols = 4, rows = 8)
    elseif n_pieces == 100
        return (cols = 10, rows = 10)
    else
        error("Nombre de pièces non supporté : $n_pieces (choisir 4, 16, 32 ou 100)")
    end
end

#%% code id=a71f42 collapsed
# --- Cellule 2 : Moteur Julia + Rendu CairoMakie ------------------------------

function generate_makie_demo_image(w::Int = 640, h::Int = 400)
    img = Matrix{RGBA{N0f8}}(undef, w, h)
    for y in 1:h, x in 1:w
        u = x / w
        v = y / h
        r = 0.10 + 0.72 * u
        g = 0.18 + 0.62 * v
        b = 0.85 - 0.50 * u
        dist = hypot(u - 0.5, (v - 0.5) * (h / w))
        if 0.19 < dist < 0.25
            r, g, b = 0.98, 0.80, 0.22
        elseif dist <= 0.19
            r, g, b = 0.10 + 0.25 * v, 0.72, 0.88
        end
        img[x, y] = RGBA{N0f8}(clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1), 1.0)
    end
    return img
end

function load_makie_image(path::AbstractString)
    raw = FileIO.load(path)
    img = collect(rotr90(RGBA{N0f8}.(raw)))
    w, h = size(img)
    w_crop = max(40, (w ÷ 40) * 40)
    h_crop = max(40, (h ÷ 40) * 40)
    x0 = max(0, (w - w_crop) ÷ 2)
    y0 = max(0, (h - h_crop) ÷ 2)
    return img[(x0 + 1):min(w, x0 + w_crop), (y0 + 1):min(h, y0 + h_crop)]
end

# Évaluation d'une courbe de Bézier cubique en Julia
@inline function cubic_bezier(p0::CairoMakie.Point2f, p1::CairoMakie.Point2f,
                              p2::CairoMakie.Point2f, p3::CairoMakie.Point2f, t::Float32)
    u = 1.0f0 - t
    return u^3 * p0 + 3.0f0 * u^2 * t * p1 + 3.0f0 * u * t^2 * p2 + t^3 * p3
end

function append_jigsaw_edge!(pts::Vector{CairoMakie.Point2f},
                             p1::CairoMakie.Point2f, p2::CairoMakie.Point2f,
                             tab_dir::Int; steps::Int = 12)
    P2 = CairoMakie.Point2f
    if tab_dir == 0
        push!(pts, p1, p2, P2(NaN32, NaN32))
        return
    end
    d = p2 - p1
    len = hypot(d[1], d[2])
    ux, uy = d[1] / len, d[2] / len
    nx, ny = -uy * tab_dir, ux * tab_dir
    s = len * 0.22f0

    pt(t, n) = P2(p1[1] + d[1] * t + nx * n, p1[2] + d[2] * t + ny * n)

    c1, c2, e1 = pt(0.35f0, 0.0f0), pt(0.38f0, -0.18f0 * s), pt(0.40f0, 0.25f0 * s)
    c3, c4, e2 = pt(0.30f0, 1.05f0 * s), pt(0.70f0, 1.05f0 * s), pt(0.60f0, 0.25f0 * s)
    c5, c6     = pt(0.62f0, -0.18f0 * s), pt(0.65f0, 0.0f0)

    for (a, b, c, e) in ((p1, c1, c2, e1), (e1, c3, c4, e2), (e2, c5, c6, p2))
        for k in 0:steps
            push!(pts, cubic_bezier(a, b, c, e, Float32(k / steps)))
        end
    end
    push!(pts, P2(NaN32, NaN32))
end

function build_jigsaw_cut_lines(w::Int, h::Int, cols::Int, rows::Int; rng = MersenneTwister(42))
    P2 = CairoMakie.Point2f
    pw = Float32(w / cols)
    ph = Float32(h / rows)
    pts = P2[]

    for r in 1:(rows - 1), c in 0:(cols - 1)
        append_jigsaw_edge!(pts, P2(c * pw, r * ph), P2((c + 1) * pw, r * ph), rand(rng, (-1, 1)))
    end
    for r in 0:(rows - 1), c in 1:(cols - 1)
        append_jigsaw_edge!(pts, P2(c * pw, r * ph), P2(c * pw, (r + 1) * ph), rand(rng, (-1, 1)))
    end
    push!(pts, P2(0, 0), P2(w, 0), P2(w, h), P2(0, h), P2(0, 0), P2(NaN32, NaN32))
    return pts
end

function build_shuffled_board(img::Matrix{RGBA{N0f8}}, cols::Int, rows::Int;
                              shuffle_board::Bool = true, seed::Int = 42)
    w, h = size(img)
    tile_w = w ÷ cols
    tile_h = h ÷ rows
    w_crop = tile_w * cols
    h_crop = tile_h * rows
    cropped = img[1:w_crop, 1:h_crop]

    !shuffle_board && return cropped

    tiles = Vector{Matrix{RGBA{N0f8}}}(undef, cols * rows)
    idx = 1
    for r in 1:rows, c in 1:cols
        xs = ((c - 1) * tile_w + 1):(c * tile_w)
        ys = ((r - 1) * tile_h + 1):(r * tile_h)
        tiles[idx] = cropped[xs, ys]
        idx += 1
    end

    rng = MersenneTwister(seed)
    order = shuffle(rng, collect(1:(cols * rows)))

    board = Matrix{RGBA{N0f8}}(undef, w_crop, h_crop)
    idx = 1
    for r in 1:rows, c in 1:cols
        xs = ((c - 1) * tile_w + 1):(c * tile_w)
        ys = ((r - 1) * tile_h + 1):(r * tile_h)
        board[xs, ys] = tiles[order[idx]]
        idx += 1
    end
    return board
end

"""
    render_makie_puzzle(; n_pieces=16, img_path="", preview=false, seed=42) -> Figure

Génère un rendu haute qualité 100 % Julia avec CairoMakie.jl :
à gauche le modèle original avec la découpe en courbes de Bézier,
à droite le puzzle mélangé.
"""
function render_makie_puzzle(; n_pieces::Int = 16, img_path::AbstractString = "",
                             preview::Bool = false, seed::Int = 42)
    M = CairoMakie.Makie

    img = (!isempty(img_path) && isfile(img_path)) ? load_makie_image(img_path) : generate_makie_demo_image()
    w, h = size(img)
    dims = grid_dimensions(n_pieces; landscape = (w >= h))
    cols, rows = dims.cols, dims.rows

    board_model    = build_shuffled_board(img, cols, rows; shuffle_board = false)
    board_shuffled = build_shuffled_board(img, cols, rows; shuffle_board = !preview, seed = seed)
    bw, bh = size(board_model)
    cuts = build_jigsaw_cut_lines(bw, bh, cols, rows; rng = MersenneTwister(seed))

    bg_dark    = M.RGBf(0.06, 0.09, 0.16)
    text_light = M.RGBf(0.97, 0.98, 0.99)
    text_muted = M.RGBf(0.58, 0.64, 0.72)

    fig = M.Figure(size = (980, 440), backgroundcolor = bg_dark)

    M.Label(fig[1, 1:2], "Rendu 100 % Julia • CairoMakie.jl — $(cols * rows) pièces ($(cols)×$(rows))",
        fontsize = 18, font = :bold, color = text_light, padding = (0, 0, 8, 4))

    # Panneau gauche : Modèle avec tracé des découpes Bézier
    ax1 = M.Axis(fig[2, 1], aspect = M.DataAspect(), backgroundcolor = bg_dark,
        title = "Modèle & découpe Bézier", titlecolor = text_muted, titlesize = 14)
    M.hidedecorations!(ax1)
    M.hidespines!(ax1)
    M.image!(ax1, (0.0, Float64(bw)), (0.0, Float64(bh)), board_model; interpolate = false)
    M.lines!(ax1, cuts; color = M.RGBAf(0.06, 0.09, 0.16, 0.85), linewidth = 1.8)
    M.limits!(ax1, -4, bw + 4, -4, bh + 4)

    # Panneau droit : Puzzle mélangé
    ax2 = M.Axis(fig[2, 2], aspect = M.DataAspect(), backgroundcolor = bg_dark,
        title = preview ? "Aperçu résolu" : "Puzzle mélangé (seed = $seed)",
        titlecolor = text_muted, titlesize = 14)
    M.hidedecorations!(ax2)
    M.hidespines!(ax2)
    M.image!(ax2, (0.0, Float64(bw)), (0.0, Float64(bh)), board_shuffled; interpolate = false)
    M.lines!(ax2, cuts; color = M.RGBAf(0.06, 0.09, 0.16, 0.85), linewidth = 1.8)
    M.limits!(ax2, -4, bw + 4, -4, bh + 4)

    M.rowsize!(fig.layout, 1, M.Auto())
    M.rowsize!(fig.layout, 2, M.Relative(0.86))

    return fig
end

#%% code id=d8dae6 collapsed
# --- Cellule 3 : Générateur d'interface Drag & Drop KaimonSlate ---------------
"""
    render_puzzle_app()

Génère le composant HTML/CSS/JS autonome rendu directement dans le navigateur
par KaimonSlate.jl (sélecteur d'image ordinateur + glisser-déposer).
"""
function render_puzzle_app()
    buttons_html = join([
        """
        <button class="pz-diff-btn $(d.pieces == 16 ? "active" : "")"
                data-pieces="$(d.pieces)"
                title="$(d.desc)">
            <span class="pz-diff-num">$(d.pieces)</span>
            <span class="pz-diff-sub">pièces</span>
        </button>
        """
        for d in PUZZLE_DIFFICULTIES
    ], "\n")

    html_content = """
    <div id="kaimon-puzzle-root" class="pz-app">
      <style>
        .pz-app {
          --bg: #0f172a;
          --panel: #1e293b;
          --panel-2: #263348;
          --border: #334155;
          --text: #f8fafc;
          --muted: #94a3b8;
          --accent: #38bdf8;
          --accent-hover: #0ea5e9;
          --success: #22c55e;
          font-family: 'Inter', system-ui, -apple-system, sans-serif;
          color: var(--text);
          background: var(--bg);
          border: 1px solid var(--border);
          border-radius: 16px;
          padding: 20px;
          max-width: 1120px;
          margin: 0 auto;
          box-shadow: 0 20px 50px rgba(0, 0, 0, 0.35);
          user-select: none;
        }
        .pz-header {
          display: flex;
          flex-wrap: wrap;
          justify-content: space-between;
          align-items: center;
          gap: 16px;
          padding-bottom: 16px;
          border-bottom: 1px solid var(--border);
          margin-bottom: 16px;
        }
        .pz-title-wrap h2 {
          margin: 0;
          font-size: 1.35rem;
          font-weight: 700;
          letter-spacing: -0.02em;
          display: flex;
          align-items: center;
          gap: 10px;
        }
        .pz-badge {
          font-size: 0.72rem;
          font-weight: 600;
          background: rgba(56, 189, 248, 0.15);
          color: var(--accent);
          border: 1px solid rgba(56, 189, 248, 0.3);
          padding: 3px 9px;
          border-radius: 999px;
        }
        .pz-title-wrap p {
          margin: 4px 0 0;
          font-size: 0.85rem;
          color: var(--muted);
        }
        .pz-controls {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          gap: 12px;
        }
        .pz-file-btn {
          display: inline-flex;
          align-items: center;
          gap: 8px;
          background: var(--accent);
          color: #082f49;
          font-weight: 600;
          font-size: 0.88rem;
          padding: 10px 16px;
          border-radius: 10px;
          cursor: pointer;
          border: none;
          transition: transform 0.12s ease, background 0.15s ease;
        }
        .pz-file-btn:hover { background: var(--accent-hover); transform: translateY(-1px); }
        .pz-file-input { display: none; }

        .pz-diff-group {
          display: flex;
          background: var(--panel);
          padding: 4px;
          border-radius: 10px;
          border: 1px solid var(--border);
          gap: 4px;
        }
        .pz-diff-btn {
          background: transparent;
          color: var(--muted);
          border: none;
          border-radius: 7px;
          padding: 6px 12px;
          cursor: pointer;
          display: flex;
          flex-direction: column;
          align-items: center;
          line-height: 1.1;
          transition: all 0.15s ease;
        }
        .pz-diff-btn:hover { color: var(--text); background: var(--panel-2); }
        .pz-diff-btn.active {
          background: var(--accent);
          color: #082f49;
          font-weight: 700;
        }
        .pz-diff-num { font-size: 0.95rem; font-weight: 700; }
        .pz-diff-sub { font-size: 0.68rem; opacity: 0.85; }

        .pz-toolbar {
          display: flex;
          flex-wrap: wrap;
          justify-content: space-between;
          align-items: center;
          gap: 12px;
          background: var(--panel);
          border: 1px solid var(--border);
          border-radius: 12px;
          padding: 10px 14px;
          margin-bottom: 14px;
        }
        .pz-stats {
          display: flex;
          align-items: center;
          gap: 18px;
          font-size: 0.86rem;
        }
        .pz-stat-item span { color: var(--muted); margin-right: 4px; }
        .pz-stat-item strong { color: var(--text); font-variant-numeric: tabular-nums; }

        .pz-actions {
          display: flex;
          align-items: center;
          gap: 8px;
        }
        .pz-btn {
          background: var(--panel-2);
          color: var(--text);
          border: 1px solid var(--border);
          border-radius: 8px;
          padding: 7px 12px;
          font-size: 0.82rem;
          font-weight: 500;
          cursor: pointer;
          transition: background 0.15s ease, border-color 0.15s ease;
        }
        .pz-btn:hover:not(:disabled) {
          background: #334155;
          border-color: #475569;
        }
        .pz-btn.toggle-on {
          border-color: var(--accent);
          color: var(--accent);
          background: rgba(56, 189, 248, 0.12);
        }
        .pz-btn:disabled { opacity: 0.45; cursor: not-allowed; }

        .pz-progress-track {
          width: 100%;
          height: 6px;
          background: var(--panel);
          border-radius: 999px;
          overflow: hidden;
          margin-bottom: 14px;
        }
        .pz-progress-fill {
          height: 100%;
          width: 0%;
          background: linear-gradient(90deg, var(--accent), var(--success));
          transition: width 0.25s ease;
        }

        .pz-stage-wrap {
          position: relative;
          width: 100%;
          height: 620px;
          background: radial-gradient(circle at center, #172033 0%, #0b1120 100%);
          border: 1px dashed var(--border);
          border-radius: 14px;
          overflow: hidden;
        }
        .pz-stage-wrap.drag-over {
          border-color: var(--accent);
          background: rgba(56, 189, 248, 0.08);
        }
        .pz-canvas {
          display: block;
          width: 100%;
          height: 100%;
          cursor: grab;
          touch-action: none;
        }
        .pz-canvas.dragging { cursor: grabbing; }

        .pz-empty {
          position: absolute;
          inset: 0;
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          text-align: center;
          padding: 24px;
          pointer-events: none;
        }
        .pz-empty-icon {
          font-size: 3rem;
          margin-bottom: 10px;
          opacity: 0.9;
        }
        .pz-empty h3 { margin: 0 0 6px; font-size: 1.1rem; }
        .pz-empty p { margin: 0; color: var(--muted); font-size: 0.88rem; max-width: 400px; }

        .pz-victory {
          position: absolute;
          inset: 0;
          background: rgba(15, 23, 42, 0.84);
          backdrop-filter: blur(6px);
          display: none;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          text-align: center;
          padding: 24px;
          z-index: 10;
        }
        .pz-victory.show { display: flex; }
        .pz-victory-card {
          background: var(--panel);
          border: 1px solid var(--success);
          border-radius: 16px;
          padding: 28px 36px;
          box-shadow: 0 20px 50px rgba(0, 0, 0, 0.5);
        }
        .pz-victory-card h3 {
          margin: 0 0 8px;
          font-size: 1.5rem;
          color: var(--success);
        }
        .pz-victory-card p {
          margin: 0 0 18px;
          color: var(--muted);
          font-size: 0.95rem;
        }
      </style>

      <!-- En-tête -->
      <div class="pz-header">
        <div class="pz-title-wrap">
          <h2>Puzzle Studio <span class="pz-badge">Julia • KaimonSlate • CairoMakie</span></h2>
          <p>Importez une image de votre ordinateur et assemblez les pièces.</p>
        </div>
        <div class="pz-controls">
          <label class="pz-file-btn">
            📁 Choisir une image
            <input type="file" id="pz-file-input" class="pz-file-input" accept="image/*" />
          </label>
          <div class="pz-diff-group" id="pz-diff-group">
            $buttons_html
          </div>
        </div>
      </div>

      <!-- Barre d'état & outils -->
      <div class="pz-toolbar">
        <div class="pz-stats">
          <div class="pz-stat-item"><span>Grille :</span><strong id="pz-stat-grid">—</strong></div>
          <div class="pz-stat-item"><span>Placées :</span><strong id="pz-stat-placed">0 / 0</strong></div>
          <div class="pz-stat-item"><span>Coups :</span><strong id="pz-stat-moves">0</strong></div>
          <div class="pz-stat-item"><span>Temps :</span><strong id="pz-stat-time">00:00</strong></div>
        </div>
        <div class="pz-actions">
          <button id="pz-btn-ghost" class="pz-btn toggle-on" disabled>👁️ Modèle</button>
          <button id="pz-btn-shuffle" class="pz-btn" disabled>🔀 Mélanger</button>
          <button id="pz-btn-solve" class="pz-btn" disabled>✨ Résoudre</button>
        </div>
      </div>

      <div class="pz-progress-track">
        <div id="pz-progress-fill" class="pz-progress-fill"></div>
      </div>

      <!-- Zone de jeu Canvas -->
      <div id="pz-stage-wrap" class="pz-stage-wrap">
        <canvas id="pz-canvas" class="pz-canvas"></canvas>

        <div id="pz-empty" class="pz-empty">
          <div class="pz-empty-icon">🧩</div>
          <h3>Aucune image sélectionnée</h3>
          <p>Cliquez sur <strong>« Choisir une image »</strong> ci-dessus ou glissez-déposez directement une photo (JPG, PNG, WebP) dans cette zone.</p>
        </div>

        <div id="pz-victory" class="pz-victory">
          <div class="pz-victory-card">
            <h3>🎉 Puzzle terminé !</h3>
            <p id="pz-victory-text">Bravo !</p>
            <button id="pz-btn-replay" class="pz-file-btn">🔄 Rejouer</button>
          </div>
        </div>
      </div>

      <script>
      (function() {
        const root = document.getElementById("kaimon-puzzle-root");
        if (!root) return;

        const fileInput    = root.querySelector("#pz-file-input");
        const diffGroup    = root.querySelector("#pz-diff-group");
        const stageWrap    = root.querySelector("#pz-stage-wrap");
        const canvas       = root.querySelector("#pz-canvas");
        const ctx          = canvas.getContext("2d");
        const emptyOverlay = root.querySelector("#pz-empty");
        const victoryEl    = root.querySelector("#pz-victory");
        const victoryText  = root.querySelector("#pz-victory-text");

        const statGrid     = root.querySelector("#pz-stat-grid");
        const statPlaced   = root.querySelector("#pz-stat-placed");
        const statMoves    = root.querySelector("#pz-stat-moves");
        const statTime     = root.querySelector("#pz-stat-time");
        const progressFill = root.querySelector("#pz-progress-fill");

        const btnGhost     = root.querySelector("#pz-btn-ghost");
        const btnShuffle   = root.querySelector("#pz-btn-shuffle");
        const btnSolve     = root.querySelector("#pz-btn-solve");
        const btnReplay    = root.querySelector("#pz-btn-replay");

        let state = {
          img: null, pieceCount: 16, cols: 4, rows: 4,
          boardX: 0, boardY: 0, boardW: 0, boardH: 0,
          pw: 0, ph: 0, pad: 0, pieces: [],
          dragging: null, dragOffsetX: 0, dragOffsetY: 0,
          showGhost: true, moves: 0, placed: 0, startTime: null, timerId: null
        };

        function computeGrid(n, imgW, imgH) {
          if (n === 4)   return { cols: 2, rows: 2 };
          if (n === 16)  return { cols: 4, rows: 4 };
          if (n === 32)  return imgW >= imgH ? { cols: 8, rows: 4 } : { cols: 4, rows: 8 };
          if (n === 100) return { cols: 10, rows: 10 };
          return { cols: 4, rows: 4 };
        }

        function resizeCanvas() {
          const rect = stageWrap.getBoundingClientRect();
          const dpr = window.devicePixelRatio || 1;
          canvas.width = Math.floor(rect.width * dpr);
          canvas.height = Math.floor(rect.height * dpr);
          ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
          if (state.img) draw();
        }

        function formatTime(ms) {
          const sec = Math.floor(ms / 1000);
          const m = String(Math.floor(sec / 60)).padStart(2, "0");
          const s = String(sec % 60).padStart(2, "0");
          return m + ":" + s;
        }

        function startTimer() {
          stopTimer();
          state.startTime = Date.now();
          statTime.textContent = "00:00";
          state.timerId = setInterval(() => {
            if (state.startTime) statTime.textContent = formatTime(Date.now() - state.startTime);
          }, 500);
        }

        function stopTimer() {
          if (state.timerId) { clearInterval(state.timerId); state.timerId = null; }
        }

        function traceEdge(c, x1, y1, x2, y2, tabDir) {
          if (tabDir === 0) { c.lineTo(x2, y2); return; }
          const dx = x2 - x1, dy = y2 - y1, len = Math.hypot(dx, dy);
          const ux = dx / len, uy = dy / len;
          const nx = -uy * tabDir, ny = ux * tabDir, s = len * 0.22;
          const pt = (t, n) => [x1 + dx * t + nx * n, y1 + dy * t + ny * n];

          const [c1x, c1y] = pt(0.35, 0), [c2x, c2y] = pt(0.38, -0.18 * s), [e1x, e1y] = pt(0.40, 0.25 * s);
          c.bezierCurveTo(c1x, c1y, c2x, c2y, e1x, e1y);
          const [c3x, c3y] = pt(0.30, 1.05 * s), [c4x, c4y] = pt(0.70, 1.05 * s), [e2x, e2y] = pt(0.60, 0.25 * s);
          c.bezierCurveTo(c3x, c3y, c4x, c4y, e2x, e2y);
          const [c5x, c5y] = pt(0.62, -0.18 * s), [c6x, c6y] = pt(0.65, 0);
          c.bezierCurveTo(c5x, c5y, c6x, c6y, x2, y2);
        }

        function tracePiecePath(c, pw, ph, edges) {
          c.beginPath();
          c.moveTo(0, 0);
          traceEdge(c, 0, 0, pw, 0, edges.top);
          traceEdge(c, pw, 0, pw, ph, edges.right);
          traceEdge(c, pw, ph, 0, ph, edges.bottom);
          traceEdge(c, 0, ph, 0, 0, edges.left);
          c.closePath();
        }

        function buildPuzzle() {
          if (!state.img) return;
          victoryEl.classList.remove("show");
          emptyOverlay.style.display = "none";

          const rect = stageWrap.getBoundingClientRect();
          const stageW = rect.width, stageH = rect.height;
          const grid = computeGrid(state.pieceCount, state.img.width, state.img.height);
          state.cols = grid.cols; state.rows = grid.rows;

          const ratio = Math.min((stageW * 0.64) / state.img.width, (stageH * 0.84) / state.img.height);
          state.boardW = Math.floor(state.img.width * ratio);
          state.boardH = Math.floor(state.img.height * ratio);
          state.boardX = Math.floor((stageW - state.boardW) / 2);
          state.boardY = Math.floor((stageH - state.boardH) / 2);

          state.pw = state.boardW / state.cols;
          state.ph = state.boardH / state.rows;
          state.pad = Math.ceil(Math.max(state.pw, state.ph) * 0.34);

          const hEdges = Array.from({ length: state.rows + 1 }, (_, r) =>
            Array.from({ length: state.cols }, () => (r === 0 || r === state.rows) ? 0 : (Math.random() < 0.5 ? 1 : -1))
          );
          const vEdges = Array.from({ length: state.rows }, () =>
            Array.from({ length: state.cols + 1 }, (_, c) => (c === 0 || c === state.cols) ? 0 : (Math.random() < 0.5 ? 1 : -1))
          );

          state.pieces = [];
          const dpr = window.devicePixelRatio || 1;
          const offW = Math.ceil(state.pw + state.pad * 2);
          const offH = Math.ceil(state.ph + state.pad * 2);

          for (let r = 0; r < state.rows; r++) {
            for (let c = 0; c < state.cols; c++) {
              const edges = {
                top: -hEdges[r][c], right: -vEdges[r][c + 1],
                bottom: hEdges[r + 1][c], left: vEdges[r][c]
              };
              const off = document.createElement("canvas");
              off.width = Math.ceil(offW * dpr);
              off.height = Math.ceil(offH * dpr);
              const octx = off.getContext("2d");
              octx.scale(dpr, dpr);
              octx.translate(state.pad, state.pad);

              octx.save();
              tracePiecePath(octx, state.pw, state.ph, edges);
              octx.clip();
              octx.drawImage(state.img, -c * state.pw, -r * state.ph, state.boardW, state.boardH);
              octx.restore();

              tracePiecePath(octx, state.pw, state.ph, edges);
              octx.lineWidth = 1.4; octx.strokeStyle = "rgba(255, 255, 255, 0.35)"; octx.stroke();
              octx.lineWidth = 0.9; octx.strokeStyle = "rgba(15, 23, 42, 0.75)"; octx.stroke();

              state.pieces.push({
                r, c,
                targetX: state.boardX + c * state.pw,
                targetY: state.boardY + r * state.ph,
                x: 0, y: 0, locked: false, sprite: off, offW, offH
              });
            }
          }

          shufflePieces();
          btnGhost.disabled = false; btnShuffle.disabled = false; btnSolve.disabled = false;
          statGrid.textContent = state.cols + " × " + state.rows;
          updateStats(); startTimer(); draw();
        }

        function shufflePieces() {
          const rect = stageWrap.getBoundingClientRect();
          const stageW = rect.width, stageH = rect.height, margin = 12;

          state.pieces.forEach((p, idx) => {
            p.locked = false;
            const leftZoneW = Math.max(40, state.boardX - state.pw - margin * 2);
            const rightStartX = state.boardX + state.boardW + margin;
            const rightZoneW = Math.max(40, stageW - rightStartX - state.pw - margin);

            if (idx % 2 === 0 && state.boardX > state.pw + margin * 2) {
              p.x = margin + Math.random() * leftZoneW;
            } else if (stageW - rightStartX > state.pw + margin) {
              p.x = rightStartX + Math.random() * rightZoneW;
            } else {
              p.x = margin + Math.random() * Math.max(10, stageW - state.pw - margin * 2);
            }
            p.y = margin + Math.random() * Math.max(10, stageH - state.ph - margin * 2);
          });

          for (let i = state.pieces.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            [state.pieces[i], state.pieces[j]] = [state.pieces[j], state.pieces[i]];
          }

          state.moves = 0; state.placed = 0;
          victoryEl.classList.remove("show");
          updateStats(); startTimer(); draw();
        }

        function updateStats() {
          const total = state.pieces.length;
          statPlaced.textContent = state.placed + " / " + total;
          statMoves.textContent = String(state.moves);
          progressFill.style.width = (total > 0 ? Math.round((state.placed / total) * 100) : 0) + "%";
        }

        function draw() {
          const rect = stageWrap.getBoundingClientRect();
          ctx.clearRect(0, 0, rect.width, rect.height);
          if (!state.img) return;

          ctx.save();
          ctx.fillStyle = "rgba(30, 41, 59, 0.55)";
          ctx.strokeStyle = "rgba(148, 163, 184, 0.35)";
          ctx.lineWidth = 2;
          ctx.fillRect(state.boardX, state.boardY, state.boardW, state.boardH);
          ctx.strokeRect(state.boardX, state.boardY, state.boardW, state.boardH);

          if (state.showGhost) {
            ctx.globalAlpha = 0.22;
            ctx.drawImage(state.img, state.boardX, state.boardY, state.boardW, state.boardH);
            ctx.globalAlpha = 1;
          }
          ctx.restore();

          for (const p of state.pieces) {
            if (p.locked) ctx.drawImage(p.sprite, p.x - state.pad, p.y - state.pad, p.offW, p.offH);
          }
          for (const p of state.pieces) {
            if (!p.locked) {
              ctx.save();
              ctx.shadowColor = p === state.dragging ? "rgba(0, 0, 0, 0.55)" : "rgba(0, 0, 0, 0.35)";
              ctx.shadowBlur = p === state.dragging ? 18 : 6;
              ctx.shadowOffsetY = p === state.dragging ? 8 : 3;
              ctx.drawImage(p.sprite, p.x - state.pad, p.y - state.pad, p.offW, p.offH);
              ctx.restore();
            }
          }
        }

        function getPointerPos(e) {
          const rect = canvas.getBoundingClientRect();
          return { x: e.clientX - rect.left, y: e.clientY - rect.top };
        }

        canvas.addEventListener("pointerdown", (e) => {
          if (!state.img) return;
          const pos = getPointerPos(e);
          for (let i = state.pieces.length - 1; i >= 0; i--) {
            const p = state.pieces[i];
            if (p.locked) continue;
            if (pos.x >= p.x && pos.x <= p.x + state.pw && pos.y >= p.y && pos.y <= p.y + state.ph) {
              state.dragging = p;
              state.dragOffsetX = pos.x - p.x;
              state.dragOffsetY = pos.y - p.y;
              state.pieces.splice(i, 1);
              state.pieces.push(p);
              canvas.classList.add("dragging");
              canvas.setPointerCapture(e.pointerId);
              draw();
              return;
            }
          }
        });

        canvas.addEventListener("pointermove", (e) => {
          if (!state.dragging) return;
          const pos = getPointerPos(e);
          state.dragging.x = pos.x - state.dragOffsetX;
          state.dragging.y = pos.y - state.dragOffsetY;
          draw();
        });

        function releasePiece() {
          if (!state.dragging) return;
          const p = state.dragging;
          state.dragging = null;
          canvas.classList.remove("dragging");
          state.moves += 1;

          const snapDist = Math.max(18, Math.min(state.pw, state.ph) * 0.34);
          if (Math.hypot(p.x - p.targetX, p.y - p.targetY) <= snapDist) {
            p.x = p.targetX; p.y = p.targetY; p.locked = true; state.placed += 1;
          }

          updateStats(); draw();

          if (state.placed === state.pieces.length && state.pieces.length > 0) {
            stopTimer();
            victoryText.textContent =
              state.pieces.length + " pièces assemblées en " + statTime.textContent + " (" + state.moves + " coups).";
            victoryEl.classList.add("show");
          }
        }

        canvas.addEventListener("pointerup", releasePiece);
        canvas.addEventListener("pointercancel", releasePiece);

        function loadFile(file) {
          if (!file || !file.type.startsWith("image/")) return;
          const reader = new FileReader();
          reader.onload = (ev) => {
            const img = new Image();
            img.onload = () => { state.img = img; buildPuzzle(); };
            img.src = ev.target.result;
          };
          reader.readAsDataURL(file);
        }

        fileInput.addEventListener("change", (e) => {
          if (e.target.files && e.target.files[0]) loadFile(e.target.files[0]);
        });
        stageWrap.addEventListener("dragover", (e) => { e.preventDefault(); stageWrap.classList.add("drag-over"); });
        stageWrap.addEventListener("dragleave", () => stageWrap.classList.remove("drag-over"));
        stageWrap.addEventListener("drop", (e) => {
          e.preventDefault(); stageWrap.classList.remove("drag-over");
          if (e.dataTransfer.files && e.dataTransfer.files[0]) loadFile(e.dataTransfer.files[0]);
        });

        diffGroup.addEventListener("click", (e) => {
          const btn = e.target.closest(".pz-diff-btn");
          if (!btn) return;
          diffGroup.querySelectorAll(".pz-diff-btn").forEach(b => b.classList.remove("active"));
          btn.classList.add("active");
          state.pieceCount = parseInt(btn.dataset.pieces, 10);
          if (state.img) buildPuzzle();
        });

        btnGhost.addEventListener("click", () => {
          state.showGhost = !state.showGhost;
          btnGhost.classList.toggle("toggle-on", state.showGhost);
          draw();
        });
        btnShuffle.addEventListener("click", () => { if (state.img) shufflePieces(); });
        btnSolve.addEventListener("click", () => {
          if (!state.img) return;
          state.pieces.forEach(p => { p.x = p.targetX; p.y = p.targetY; p.locked = true; });
          state.placed = state.pieces.length; stopTimer(); updateStats(); draw();
        });
        btnReplay.addEventListener("click", () => { if (state.img) shufflePieces(); });
        window.addEventListener("resize", () => { resizeCanvas(); if (state.img) buildPuzzle(); });

        resizeCanvas();
      })();
      </script>
    </div>
    """

    return Base.HTML(html_content)
end

#%% code id=39530c
# --- Cellule 4 : Affichage de l'application Drag & Drop -----------------------
render_puzzle_app()

#%% md id=8e2b14
@md"""
### Rendu 100 % Julia avec CairoMakie.jl
Utilisez les contrôles `@bind` ci-dessous pour changer le nombre de pièces (`4`, `16`, `32`, `100`) et le mélange (`seed`) en temps réel.
"""

#%% code id=b10001
# --- Contrôle @bind : Nombre de pièces ----------------------------------------
@bind makie_pieces Select([4, 16, 32, 100])

#%% code id=b10002
# --- Contrôle @bind : Graine de mélange ---------------------------------------
@bind makie_seed Slider(1:50)

#%% code id=f4c902
# --- Cellule 5 : Affichage réactif de la figure CairoMakie --------------------
render_makie_puzzle(n_pieces = makie_pieces, img_path = "", preview = false, seed = makie_seed)

# ╔═╡ Slate.config · per-notebook settings (Settings panel)
#   docid = 4c9611c2-93cf-4a2d-9453-640ba0e122aa
#   format = 2
# ╚═╡