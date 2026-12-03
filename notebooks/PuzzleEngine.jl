module PuzzleEngine

using FileIO
using Colors
using FixedPointNumbers
using Random

export PuzzleState, load_image_for_makie, generate_demo_image,
       build_puzzle, shuffle_puzzle!, swap_pieces!,
       render_board, is_solved, count_correct_pieces, grid_dimensions

"""
    grid_dimensions(n_pieces, width, height) -> (cols, rows)

Calcule les dimensions de la grille pour 4, 16, 32 ou 100 pièces.
Pour 32 pièces, adapte l'orientation (8×4 ou 4×8) au format de l'image.
"""
function grid_dimensions(n_pieces::Int, width::Int, height::Int)
    if n_pieces == 4
        return (2, 2)
    elseif n_pieces == 16
        return (4, 4)
    elseif n_pieces == 32
        return width >= height ? (8, 4) : (4, 8)
    elseif n_pieces == 100
        return (10, 10)
    else
        error("Nombre de pièces non supporté : $n_pieces (choisir 4, 16, 32 ou 100)")
    end
end

"""
    load_image_for_makie(path) -> Matrix{RGBA{N0f8}}

Charge une image depuis le disque et l'oriente correctement pour Makie (rotr90).
"""
function load_image_for_makie(path::AbstractString)
    raw = FileIO.load(path)
    rgba = RGBA{N0f8}.(raw)
    return collect(rotr90(rgba))
end

"""
    generate_demo_image(w=800, h=600) -> Matrix{RGBA{N0f8}}

Génère une image géométrique colorée par défaut pour tester l'application au lancement.
"""
function generate_demo_image(w::Int=800, h::Int=600)
    img = Matrix{RGBA{N0f8}}(undef, w, h)
    for y in 1:h, x in 1:w
        u = x / w
        v = y / h
        r = 0.15 + 0.75 * u
        g = 0.20 + 0.65 * v
        b = 0.85 - 0.55 * u
        # Motif circulaire au centre pour donner des repères visuels
        dist = hypot(u - 0.5, (v - 0.5) * (h / w))
        if 0.18 < dist < 0.24
            r, g, b = 0.98, 0.82, 0.25
        elseif dist <= 0.18
            r, g, b = 0.12 + 0.3 * v, 0.72, 0.85
        end
        img[x, y] = RGBA{N0f8}(clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1), 1.0)
    end
    return img
end

mutable struct PuzzleState
    original::Matrix{RGBA{N0f8}}
    cropped::Matrix{RGBA{N0f8}}
    tiles::Vector{Matrix{RGBA{N0f8}}}
    order::Vector{Int}
    cols::Int
    rows::Int
    tile_w::Int
    tile_h::Int
    moves::Int
end

"""
    build_puzzle(img, n_pieces; shuffle=true) -> PuzzleState

Découpe l'image en `n_pieces` tuiles de dimensions identiques.
"""
function build_puzzle(img::Matrix{RGBA{N0f8}}, n_pieces::Int; shuffle::Bool=true)
    w, h = size(img)
    cols, rows = grid_dimensions(n_pieces, w, h)

    tile_w = w ÷ cols
    tile_h = h ÷ rows
    w_crop = tile_w * cols
    h_crop = tile_h * rows

    # Recadrage centré pour obtenir des tuiles parfaitement égales
    x0 = (w - w_crop) ÷ 2
    y0 = (h - h_crop) ÷ 2
    cropped = img[(x0 + 1):(x0 + w_crop), (y0 + 1):(y0 + h_crop)]

    tiles = Vector{Matrix{RGBA{N0f8}}}(undef, cols * rows)
    idx = 1
    for r in 1:rows, c in 1:cols
        xs = ((c - 1) * tile_w + 1):(c * tile_w)
        ys = ((r - 1) * tile_h + 1):(r * tile_h)
        tiles[idx] = cropped[xs, ys]
        idx += 1
    end

    order = collect(1:(cols * rows))
    state = PuzzleState(img, cropped, tiles, order, cols, rows, tile_w, tile_h, 0)
    shuffle && shuffle_puzzle!(state)
    return state
end

function shuffle_puzzle!(state::PuzzleState)
    n = length(state.order)
    state.moves = 0
    if n <= 1
        return state
    end
    # Évite un mélange qui laisserait le puzzle déjà résolu
    while true
        shuffle!(state.order)
        state.order != collect(1:n) && break
    end
    return state
end

function swap_pieces!(state::PuzzleState, idx1::Int, idx2::Int)
    idx1 == idx2 && return false
    state.order[idx1], state.order[idx2] = state.order[idx2], state.order[idx1]
    state.moves += 1
    return true
end

count_correct_pieces(state::PuzzleState) = count(i -> state.order[i] == i, eachindex(state.order))

is_solved(state::PuzzleState) = count_correct_pieces(state) == length(state.order)

"""
    render_board(state; preview=false) -> Matrix{RGBA{N0f8}}

Assemble la matrice complète du plateau actuel pour l'affichage.
"""
function render_board(state::PuzzleState; preview::Bool=false)
    preview && return copy(state.cropped)

    board = Matrix{RGBA{N0f8}}(undef, state.cols * state.tile_w, state.rows * state.tile_h)
    idx = 1
    for r in 1:state.rows, c in 1:state.cols
        xs = ((c - 1) * state.tile_w + 1):(c * state.tile_w)
        ys = ((r - 1) * state.tile_h + 1):(r * state.tile_h)
        board[xs, ys] = state.tiles[state.order[idx]]
        idx += 1
    end
    return board
end

end # module