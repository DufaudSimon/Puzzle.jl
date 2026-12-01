try; import KaimonSlate; catch; error("This is a Kaimon Slate notebook — running it as plain Julia needs the KaimonSlate runtime in this environment. Add it with `import Pkg; Pkg.add(\"KaimonSlate\")`, or open it in Kaimon Slate."); end; KaimonSlate.standalone!(@__MODULE__; dir=@__DIR__)

#%% md id=500b5c collapsed
@md"""
==============================================================================
Application Puzzle Interactif pour KaimonSlate.jl
Fonctionnalités :
  - Sélecteur d'image intégré (clic ou glisser-déposer depuis l'ordinateur)
  - Découpage dynamique en 4, 16, 32 ou 100 pièces (adaptation auto portrait/paysage)
  - Vraies formes de pièces de puzzle emboîtables (courbes de Bézier)
  - Drag & Drop fluide, magnétisme (snap), aperçu fantôme, chrono & compteur
==============================================================================
"""

#%% code id=219851 collapsed
# --- Cellule 1 : Configuration métier côté Julia ------------------------------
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

#%% code id=d8dae6 collapsed
# --- Cellule 2 : Générateur d'interface KaimonSlate ---------------------------
"""
    render_puzzle_app()

Génère le composant HTML/CSS/JS autonome rendu directement dans le navigateur
par KaimonSlate.jl.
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
          <h2>Puzzle Studio <span class="pz-badge">Julia • KaimonSlate</span></h2>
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
          img: null,
          pieceCount: 16,
          cols: 4,
          rows: 4,
          boardX: 0,
          boardY: 0,
          boardW: 0,
          boardH: 0,
          pw: 0,
          ph: 0,
          pad: 0,
          pieces: [],
          dragging: null,
          dragOffsetX: 0,
          dragOffsetY: 0,
          showGhost: true,
          moves: 0,
          placed: 0,
          startTime: null,
          timerId: null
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
            if (state.startTime) {
              statTime.textContent = formatTime(Date.now() - state.startTime);
            }
          }, 500);
        }

        function stopTimer() {
          if (state.timerId) {
            clearInterval(state.timerId);
            state.timerId = null;
          }
        }

        // Tracé symétrique d'un côté de pièce (garantit un emboîtement parfait)
        function traceEdge(c, x1, y1, x2, y2, tabDir) {
          if (tabDir === 0) {
            c.lineTo(x2, y2);
            return;
          }
          const dx = x2 - x1;
          const dy = y2 - y1;
          const len = Math.hypot(dx, dy);
          const ux = dx / len;
          const uy = dy / len;
          // Normale perpendiculaire
          const nx = -uy * tabDir;
          const ny = ux * tabDir;
          const s = len * 0.22;

          const pt = (t, n) => [
            x1 + dx * t + nx * n,
            y1 + dy * t + ny * n
          ];

          const [c1x, c1y] = pt(0.35, 0);
          const [c2x, c2y] = pt(0.38, -0.18 * s);
          const [e1x, e1y] = pt(0.40, 0.25 * s);
          c.bezierCurveTo(c1x, c1y, c2x, c2y, e1x, e1y);

          const [c3x, c3y] = pt(0.30, 1.05 * s);
          const [c4x, c4y] = pt(0.70, 1.05 * s);
          const [e2x, e2y] = pt(0.60, 0.25 * s);
          c.bezierCurveTo(c3x, c3y, c4x, c4y, e2x, e2y);

          const [c5x, c5y] = pt(0.62, -0.18 * s);
          const [c6x, c6y] = pt(0.65, 0);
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
          const stageW = rect.width;
          const stageH = rect.height;

          const grid = computeGrid(state.pieceCount, state.img.width, state.img.height);
          state.cols = grid.cols;
          state.rows = grid.rows;

          // Dimensionne le plateau au centre en conservant le ratio de la photo
          const maxBoardW = stageW * 0.64;
          const maxBoardH = stageH * 0.84;
          const ratio = Math.min(maxBoardW / state.img.width, maxBoardH / state.img.height);
          state.boardW = Math.floor(state.img.width * ratio);
          state.boardH = Math.floor(state.img.height * ratio);
          state.boardX = Math.floor((stageW - state.boardW) / 2);
          state.boardY = Math.floor((stageH - state.boardH) / 2);

          state.pw = state.boardW / state.cols;
          state.ph = state.boardH / state.rows;
          state.pad = Math.ceil(Math.max(state.pw, state.ph) * 0.34);

          // Génération des languettes internes cohérentes
          const hEdges = Array.from({ length: state.rows + 1 }, (_, r) =>
            Array.from({ length: state.cols }, () =>
              (r === 0 || r === state.rows) ? 0 : (Math.random() < 0.5 ? 1 : -1)
            )
          );
          const vEdges = Array.from({ length: state.rows }, () =>
            Array.from({ length: state.cols + 1 }, (_, c) =>
              (c === 0 || c === state.cols) ? 0 : (Math.random() < 0.5 ? 1 : -1)
            )
          );

          state.pieces = [];
          const dpr = window.devicePixelRatio || 1;
          const offW = Math.ceil(state.pw + state.pad * 2);
          const offH = Math.ceil(state.ph + state.pad * 2);

          for (let r = 0; r < state.rows; r++) {
            for (let c = 0; c < state.cols; c++) {
              const edges = {
                top:    -hEdges[r][c],
                right:  -vEdges[r][c + 1],
                bottom:  hEdges[r + 1][c],
                left:    vEdges[r][c]
              };

              // Pré-rendu haute netteté de chaque pièce sur un canvas dédié
              const off = document.createElement("canvas");
              off.width = Math.ceil(offW * dpr);
              off.height = Math.ceil(offH * dpr);
              const octx = off.getContext("2d");
              octx.scale(dpr, dpr);
              octx.translate(state.pad, state.pad);

              octx.save();
              tracePiecePath(octx, state.pw, state.ph, edges);
              octx.clip();
              octx.drawImage(
                state.img,
                -c * state.pw,
                -r * state.ph,
                state.boardW,
                state.boardH
              );
              octx.restore();

              // Contour subtil effet carton découpé
              tracePiecePath(octx, state.pw, state.ph, edges);
              octx.lineWidth = 1.4;
              octx.strokeStyle = "rgba(255, 255, 255, 0.35)";
              octx.stroke();
              octx.lineWidth = 0.9;
              octx.strokeStyle = "rgba(15, 23, 42, 0.75)";
              octx.stroke();

              state.pieces.push({
                r, c,
                targetX: state.boardX + c * state.pw,
                targetY: state.boardY + r * state.ph,
                x: 0,
                y: 0,
                locked: false,
                sprite: off,
                offW,
                offH
              });
            }
          }

          shufflePieces();
          btnGhost.disabled = false;
          btnShuffle.disabled = false;
          btnSolve.disabled = false;
          statGrid.textContent = state.cols + " × " + state.rows;
          updateStats();
          startTimer();
          draw();
        }

        function shufflePieces() {
          const rect = stageWrap.getBoundingClientRect();
          const stageW = rect.width;
          const stageH = rect.height;
          const margin = 12;

          state.pieces.forEach((p, idx) => {
            p.locked = false;
            // Répartit les pièces sur les côtés gauche et droit du plateau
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

          // Mélange l'ordre de superposition (z-index)
          for (let i = state.pieces.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            [state.pieces[i], state.pieces[j]] = [state.pieces[j], state.pieces[i]];
          }

          state.moves = 0;
          state.placed = 0;
          victoryEl.classList.remove("show");
          updateStats();
          startTimer();
          draw();
        }

        function updateStats() {
          const total = state.pieces.length;
          statPlaced.textContent = state.placed + " / " + total;
          statMoves.textContent = String(state.moves);
          const pct = total > 0 ? Math.round((state.placed / total) * 100) : 0;
          progressFill.style.width = pct + "%";
        }

        function draw() {
          const rect = stageWrap.getBoundingClientRect();
          ctx.clearRect(0, 0, rect.width, rect.height);
          if (!state.img) return;

          // Cadre du plateau
          ctx.save();
          ctx.fillStyle = "rgba(30, 41, 59, 0.55)";
          ctx.strokeStyle = "rgba(148, 163, 184, 0.35)";
          ctx.lineWidth = 2;
          ctx.fillRect(state.boardX, state.boardY, state.boardW, state.boardH);
          ctx.strokeRect(state.boardX, state.boardY, state.boardW, state.boardH);

          // Aperçu fantôme (modèle en transparence)
          if (state.showGhost) {
            ctx.globalAlpha = 0.22;
            ctx.drawImage(state.img, state.boardX, state.boardY, state.boardW, state.boardH);
            ctx.globalAlpha = 1;
          }
          ctx.restore();

          // 1. Pièces verrouillées en arrière-plan
          for (const p of state.pieces) {
            if (p.locked) {
              ctx.drawImage(p.sprite, p.x - state.pad, p.y - state.pad, p.offW, p.offH);
            }
          }

          // 2. Pièces libres au premier plan
          for (const p of state.pieces) {
            if (!p.locked) {
              ctx.save();
              if (p === state.dragging) {
                ctx.shadowColor = "rgba(0, 0, 0, 0.55)";
                ctx.shadowBlur = 18;
                ctx.shadowOffsetY = 8;
              } else {
                ctx.shadowColor = "rgba(0, 0, 0, 0.35)";
                ctx.shadowBlur = 6;
                ctx.shadowOffsetY = 3;
              }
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
          // Recherche de la pièce libre la plus haute sous le curseur
          for (let i = state.pieces.length - 1; i >= 0; i--) {
            const p = state.pieces[i];
            if (p.locked) continue;
            if (pos.x >= p.x && pos.x <= p.x + state.pw && pos.y >= p.y && pos.y <= p.y + state.ph) {
              state.dragging = p;
              state.dragOffsetX = pos.x - p.x;
              state.dragOffsetY = pos.y - p.y;
              // Passe la pièce au premier plan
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
          const dist = Math.hypot(p.x - p.targetX, p.y - p.targetY);
          if (dist <= snapDist) {
            p.x = p.targetX;
            p.y = p.targetY;
            p.locked = true;
            state.placed += 1;
          }

          updateStats();
          draw();

          if (state.placed === state.pieces.length && state.pieces.length > 0) {
            stopTimer();
            victoryText.textContent =
              state.pieces.length + " pièces assemblées en " +
              statTime.textContent + " (" + state.moves + " coups).";
            victoryEl.classList.add("show");
          }
        }

        canvas.addEventListener("pointerup", releasePiece);
        canvas.addEventListener("pointercancel", releasePiece);

        // Chargement d'une image depuis le disque
        function loadFile(file) {
          if (!file || !file.type.startsWith("image/")) return;
          const reader = new FileReader();
          reader.onload = (ev) => {
            const img = new Image();
            img.onload = () => {
              state.img = img;
              buildPuzzle();
            };
            img.src = ev.target.result;
          };
          reader.readAsDataURL(file);
        }

        fileInput.addEventListener("change", (e) => {
          if (e.target.files && e.target.files[0]) loadFile(e.target.files[0]);
        });

        // Support du glisser-déposer direct de fichier image
        stageWrap.addEventListener("dragover", (e) => {
          e.preventDefault();
          stageWrap.classList.add("drag-over");
        });
        stageWrap.addEventListener("dragleave", () => stageWrap.classList.remove("drag-over"));
        stageWrap.addEventListener("drop", (e) => {
          e.preventDefault();
          stageWrap.classList.remove("drag-over");
          if (e.dataTransfer.files && e.dataTransfer.files[0]) {
            loadFile(e.dataTransfer.files[0]);
          }
        });

        // Sélecteur de nombre de pièces (4, 16, 32, 100)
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

        btnShuffle.addEventListener("click", () => {
          if (state.img) shufflePieces();
        });

        btnSolve.addEventListener("click", () => {
          if (!state.img) return;
          state.pieces.forEach(p => {
            p.x = p.targetX;
            p.y = p.targetY;
            p.locked = true;
          });
          state.placed = state.pieces.length;
          stopTimer();
          updateStats();
          draw();
        });

        btnReplay.addEventListener("click", () => {
          if (state.img) shufflePieces();
        });

        window.addEventListener("resize", () => {
          resizeCanvas();
          if (state.img) buildPuzzle();
        });

        resizeCanvas();
      })();
      </script>
    </div>
    """

    return Base.HTML(html_content)
end

#%% code id=39530c
# --- Cellule 3 : Affichage de l'application dans le notebook ------------------
render_puzzle_app()

# ╔═╡ Slate.config · per-notebook settings (Settings panel)
#   docid = 4c9611c2-93cf-4a2d-9453-640ba0e122aa
#   format = 2
# ╚═╡
