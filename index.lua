-- =========================================================
--  FENN CLIMB DS v2  -  MicroLua DS 4.7
--  Arquivos na pasta: index.lua, tiles.png, fox.png (com frames azuis nas rows 4-5), soundbank.bin
--
--  OTIMIZACAO (o mesmo principio dos jogos comerciais de DS):
--  * O cenario de cada sala e montado UMA vez num Canvas quando a
--    sala carrega. A cada quadro so mudamos a posicao (camera),
--    igual aos fundos de tiles que a GPU do DS rola sozinha.
--  * Os graficos ficam na VRAM (tiles.png e fox.png).
--  * A tela de baixo tambem e um Canvas pronto: so os numeros mudam.
--  * Se o FPS cair, a fisica roda 2 passos por quadro para o jogo
--    nao ficar em camera lenta.
--  Zoom 1.5x: blocos de 12 px, raposa de 24 px (mostra 21x16 blocos).
--  Fundos procedurais por mundo + transicao entre mundos.
--  Som: load mais robusto do soundbank.
--
--  Controles: D-PAD mover | A/B pular | X/Y/R/L dash | SELECT reinicia
--             START pausa
-- =========================================================

local function MAIN()
local floor, max, min, sqrt, sin, cos, abs = math.floor, math.max, math.min, math.sqrt, math.sin, math.cos, math.abs
local GW, GH = 32, 42          -- sala em blocos de 8 px (logica do jogo)
local Z = 1.5                  -- zoom: bloco de 8 px logicos vira 12 px na tela
local TS, FS = 12, 24          -- tamanho do bloco e da raposa na tela
local SW, SH = 256, 192
local MAXCX, MAXCY = GW * TS - SW, GH * TS - SH
local CAM_FOCUS_Y = 100         -- jogador mais alto = mais cenario visivel acima
local CAM_LOOK_UP = 24         -- olha mais para cima durante subida
local CAM_LOOK_DOWN = 16       -- olha um pouco para baixo na queda

local function round(v) return floor(v + 0.5) end
local function sign(v) if v > 0 then return 1 elseif v < 0 then return -1 end return 0 end
local function hex(h)
  return Color.new(floor(tonumber(h:sub(1, 2), 16) / 8), floor(tonumber(h:sub(3, 4), 16) / 8), floor(tonumber(h:sub(5, 6), 16) / 8))
end
local function rect(s, x0, y0, x1, y1, c) screen.drawFillRect(s, x0, y0, x1, y1, c) end

-- ---------- imagens (na VRAM) ----------
local DIRS = { "", "/lua/scripts/FennClimb/" }
pcall(function()
  local cd = System.currentDirectory()
  if cd and cd ~= "" then
    if cd:sub(-1) ~= "/" then cd = cd .. "/" end
    table.insert(DIRS, 2, cd)
  end
  for _, e in ipairs(System.listDirectory("/lua/scripts/") or {}) do
    if e.isDir and e.name ~= "." and e.name ~= ".." then DIRS[#DIRS + 1] = "/lua/scripts/" .. e.name .. "/" end
  end
end)
local function findFile(name)
  for _, d in ipairs(DIRS) do
    local f = io.open(d .. name, "rb")
    if f then f:close(); return d .. name end
  end
end
local function loadImg(name, optional)
  local path = findFile(name) or name
  local ok, img = pcall(Image.load, path, VRAM)
  if ok and img then return img end
  if optional then return nil end
  error("Nao consegui carregar " .. name .. " (" .. tostring(img) .. "). Coloque na pasta do index.lua")
end
local TILES = loadImg("tiles.png")
local FOX = loadImg("fox.png")
local LOGO = loadImg("logo.png", true)

-- ---------- som (soundbank.bin) ----------
-- As musicas sao amostras WAV em loop tocadas como efeitos (startSFX),
-- o que funciona melhor no MicroLua que o player de modulos.
-- IDs iguais aos do soundbank.h gerado pelo mmutil:
local MUS = { menu = 0, stage = 1 }
local SFX = { jump = 2, walljump = 3, dash = 4, spring = 5, crystal = 6, brk = 7, death = 8, berry = 9, clear = 10 }
local SND, sndOn, curMusic, musH = false, true, nil, nil
local SND_MSG = "sem soundbank.bin"
if Sound and Sound.loadBank then
  local p = findFile("musicas.bin") or findFile("soundbank.bin")
  local count = 0
  if p then
    pcall(function() local f = io.open(p, "rb"); count = f:read(1):byte(); f:close() end)
  end
  if count >= 19 then  -- banco novo (pode vir com o nome soundbank.bin)
    MUS = { menu = 0, w1 = 1, w2 = 2, w3 = 3, w4 = 4, w5 = 5, w6 = 6, ci = 7, cf = 8, boss = 9 }
    SFX = { jump = 10, walljump = 11, dash = 12, spring = 13, crystal = 14, brk = 15, death = 16, berry = 17, clear = 18 }
  end
  if p then
    if pcall(Sound.loadBank, p) then
      local ok = pcall(function()
        Sound.loadSFX(MUS.menu); if MUS.stage then Sound.loadSFX(MUS.stage) end
        for _, id in pairs(SFX) do Sound.loadSFX(id) end
      end)
      SND = ok
      SND_MSG = ok and "ok" or "erro ao carregar sons"
    else SND_MSG = "erro ao abrir soundbank" end
  end
end
local function music(name)
  if not SND or curMusic == name then return end
  if musH then pcall(Sound.stopSFX, musH); musH = nil end
  -- so a musica atual (e a do menu) ficam na memoria
  if MUS.w1 then
    if curMusic and curMusic ~= "menu" and curMusic ~= name then pcall(Sound.unloadSFX, MUS[curMusic]) end
    if name ~= "menu" then pcall(Sound.loadSFX, MUS[name]) end
  end
  curMusic = name
  if not sndOn then return end
  local ok, h = pcall(Sound.startSFX, MUS[name])
  if ok and h then
    musH = h
    pcall(Sound.setSFXVolume, h, 255)
  end
end
local function sfx(name)
  if SND and sndOn and SFX[name] then
    local ok, h = pcall(Sound.startSFX, SFX[name])
    if ok and h then pcall(Sound.setSFXVolume, h, 100) end
  end
end
local function setSound(on)
  sndOn = on
  if not SND then return end
  local m = curMusic
  if musH then pcall(Sound.stopSFX, musH); musH = nil end
  curMusic = nil
  if on and m then music(m) end
end

local WHITE, BLACK, GREY, DARK = hex("ffffff"), hex("000000"), hex("9a98c0"), hex("12101f")
local ORANGE, BLUE, RED, YEL, CYAN = hex("ff8a2a"), hex("4aa8ff"), hex("ff4d6d"), hex("ffd23f"), hex("7df9ff")
local PANEL, PANEL2, CRACK = hex("1d1936"), hex("2c2654"), hex("a8744a")

-- ---------- dados ----------
local K = { GRAV = 0.26, JUMP = -4.8, WJ = -4.5, SPRING = -6.7, MAXVY = 3.2,
  DASHV = 4.2, DASHT = 8, DASHCD = 12, WALK = 1.65, ACC = 0.36, AACC = 0.29, FRIC = 0.22, AFRIC = 0.045 }

local WORLDS = {
  { n = "Floresta da Aurora", sub = "onde tudo comeca", sky = { "2b2a5e", "ff9e7d" }, far = { "6a4f94", "4a3a78" }, acc = "ffd23f", stars = false,
    tips = { "D-PAD: mover", "A/B: pular (segure=alto)", "Pule na parede: wall jump", "Molas lancam bem alto" } },
  { n = "Cavernas de Cristal", sub = "o dash desperta", sky = { "0a0820", "2d1f6b" }, far = { "2e2a6b", "1c1a4a" }, acc = "6fe0ff", stars = true,
    tips = { "X/Y/R/L: DASH 8 direcoes", "1 dash no ar: pise ou", "  toque num cristal", "Caixas quebram c/ dash" } },
  { n = "Geleiras do Vento", sub = "o chao escorrega", sky = { "ff5f8f", "ffd58a" }, far = { "c0507d", "8a3a72" }, acc = "ffffff", stars = false,
    tips = { "O gelo escorrega", "O vento empurra", "Nao pare nas plataformas", "Use o impulso p/ subir" } },
  { n = "Ceu Negro", sub = "todas as regras juntas", sky = { "030414", "090d2d" }, far = { "11183d", "080d27" }, acc = "d9d4ff", stars = true,
    tips = { "Gelo, vento, molas", "e rachados juntos", "Caixas quebram c/ dash", "O chao nao perdoa" } },
  { n = "Cidade das Nuvens", sub = "ilhas que nunca param", sky = { "172b62", "72c8e8" }, far = { "4d6ca5", "263b70" }, acc = "ffd76e", stars = false,
    tips = { "Plataformas moveis", "formam a rota", "Molas atravessam vaos", "Dash corrige o salto" } },
  { n = "Nucleo Estelar", sub = "a ultima subida", sky = { "02020d", "16104a" }, far = { "29205e", "100d2d" }, acc = "ff8de1", stars = true,
    tips = { "Tudo junto agora", "Salas mais estreitas", "Quebre o nucleo", "O topo e alem das estrelas" } },
}
local PLANS = {
  { { "escada", 0 }, { "poco", 0 }, { "laminas", 1 }, { "movel", 0 } },
  { { "rachado", 0 }, { "vao", 0 }, { "rachado", 1 }, { "movel", 1 } },
  { { "gelo", 0 }, { "vento", 0 }, { "gelo", 1 }, { "vento", 1 } },
  { { "rachado", 1 }, { "gelo", 2 }, { "vento", 2 }, { "vao", 2 } },
  { { "movel", 2 }, { "escada", 2 }, { "vao", 2 }, { "vento", 2 } },
  { { "rachado", 3 }, { "gelo", 3 }, { "vento", 3 }, { "vao", 3 } },
}
local FASE_NAMES = {
  { "Molas da Floresta", "Poco das Raizes", "Ilhas da Aurora", "Elevador Verde" },
  { "Parede Fraturada", "Vao de Cristal", "Piso Podre", "Camara de Impacto" },
  { "Geleira Suspensa", "Corrente Polar", "Vidro Inclinado", "Rajada Longa" },
  { "Convergencia", "Ultima Orbita", "Cume do Ceu Negro", "Queda das Estrelas" },
  { "Pouso nas Nuvens", "Torres Suspensas", "Transito Celeste", "Ultimo Elevador" },
  { "Nucleo Instavel", "Orbita Partida", "Tempestade Solar", "Coracao da Montanha" },
}
local SETS = {
  escada = { { 2, 35, 10 }, { 16, 30, 7 }, { 23, 25, 7 }, { 12, 20, 7 }, { 2, 15, 7 }, { 13, 10, 12 } },
  poco = { { 11, 35, 10 }, { 3, 30, 6 }, { 12, 25, 8 }, { 23, 20, 6 }, { 13, 15, 7 }, { 4, 10, 8 } },
  vao = { { 2, 35, 8 }, { 14, 30, 6 }, { 24, 25, 6 }, { 13, 20, 6 }, { 2, 15, 7 }, { 14, 10, 11 } },
  laminas = { { 2, 35, 11 }, { 16, 30, 11 }, { 3, 25, 11 }, { 18, 20, 9 }, { 5, 15, 11 }, { 18, 10, 11 } },
  gelo = { { 1, 35, 11 }, { 15, 30, 9 }, { 4, 25, 8 }, { 16, 20, 9 }, { 5, 15, 8 }, { 16, 10, 12 } },
  vento = { { 1, 35, 12 }, { 16, 30, 8 }, { 6, 25, 7 }, { 17, 20, 7 }, { 5, 15, 9 }, { 18, 10, 10 } },
  movel = { { 2, 35, 9 }, { 15, 30, 9 }, { 4, 25, 8 }, { 12, 20, 10 }, { 20, 15, 8 }, { 7, 10, 9 } },
  rachado = { { 1, 35, 10 }, { 14, 30, 8 }, { 24, 25, 6 }, { 13, 20, 8 }, { 2, 15, 8 }, { 14, 10, 11 } },
}
local OFFS = { { 0, 1, 0, -1, 1, 0 }, { 1, 0, -1, 1, 0, -1 }, { -1, 1, 0, 0, 1, -1 } }

-- ---------- save ----------
local SV = { unlocked = 1, deaths = 0, ber = {} }
local SAVES = { "sd:/fennclimb.sav", "fat:/fennclimb.sav", "fennclimb.sav" }
-- ---------- idioma ----------
local LANG = 1  -- 1 portugues, 2 ingles, 3 espanhol
local DICT = {
  ["JOGAR"] = { "PLAY", "JUGAR" }, ["FASES"] = { "LEVELS", "FASES" }, ["OPCOES"] = { "OPTIONS", "OPCIONES" },
  ["VOLTAR"] = { "BACK", "VOLVER" }, ["IDIOMA"] = { "LANGUAGE", "IDIOMA" },
  ["ESCALE A MONTANHA!"] = { "CLIMB THE MOUNTAIN!", "SUBE LA MONTANA!" }, ["aperte A"] = { "press A", "pulsa A" },
  ["D-PAD + A ou toque"] = { "D-PAD + A or touch", "D-PAD + A o toca" },
  ["PAUSA"] = { "PAUSE", "PAUSA" }, ["CONTINUAR"] = { "CONTINUE", "CONTINUAR" },
  ["REINICIAR SALA"] = { "RESTART ROOM", "REINICIAR SALA" }, ["VOLTAR AO MAPA"] = { "BACK TO MAP", "VOLVER AL MAPA" },
  ["SOM"] = { "SOUND", "SONIDO" }, ["FASE CONCLUIDA!"] = { "LEVEL COMPLETE!", "FASE SUPERADA!" },
  ["Fases:    "] = { "Levels:   ", "Fases:    " }, ["Morangos: "] = { "Berries:  ", "Fresas:   " },
  ["Mortes:   "] = { "Deaths:   ", "Muertes:  " },
  ["FIM"] = { "THE END", "FIN" }, ["JORNADA COMPLETA"] = { "JOURNEY COMPLETE", "VIAJE COMPLETO" },
  ["Enfim, um bom descanso."] = { "Time for a well-earned rest.", "Por fin, un buen descanso." },
  ["Toque para voltar"] = { "Touch to return", "Toca para volver" },
}
local function tr(t)
  if LANG == 1 then return t end
  local d = DICT[t]
  return d and d[LANG - 1] or t
end
local LANGS = { "sd:/fennclimb.lang", "fat:/fennclimb.lang", "fennclimb.lang" }
local function langFile(mode)
  for _, p in ipairs(LANGS) do
    local ok, f = pcall(io.open, p, mode)
    if ok and f then return f end
  end
end
pcall(function() local f = langFile("r"); if f then LANG = tonumber(f:read(1)) or 1; f:close() end end)
if LANG < 1 or LANG > 3 then LANG = 1 end
local function setLang(n)
  LANG = n
  pcall(function() local f = langFile("w"); if f then f:write(tostring(n)); f:close() end end)
end

local function openSave(mode)
  for _, p in ipairs(SAVES) do
    local ok, f = pcall(io.open, p, mode)
    if ok and f then return f end
  end
end
local function saveGame()
  pcall(function()
    local f = openSave("w")
    if not f then return end
    local keys = {}
    for k in pairs(SV.ber) do keys[#keys + 1] = k end
    f:write(SV.unlocked .. "\n" .. SV.deaths .. "\n" .. table.concat(keys, ",") .. "\n")
    f:close()
  end)
end
local function loadGame()
  pcall(function()
    local f = openSave("r")
    if not f then return end
    SV.unlocked = tonumber(f:read("*l")) or 1
    SV.deaths = tonumber(f:read("*l")) or 0
    for k in (f:read("*l") or ""):gmatch("[^,]+") do SV.ber[k] = true end
    f:close()
  end)
end

-- ---------- estado ----------
local L, P
local S = { w = 1, f = 1, deaths = 0, frames = 0, berries = 0 }
local camX, camY, tick, parts = 0, 0, 0, {}
local roomCv, bgCv, hudCv, mapCv, accC
local skyTop, skyBot
local drawBg
local fade
local readClock, lastT, physAcc = nil, 0, 0
-- o nome da funcao do relogio muda entre versoes: testa antes de usar
pcall(function()
  local c = Timer.new()
  pcall(function() c:start() end)
  for _, f in ipairs({ function() return c:time() end, function() return c:getTime() end, function() return Timer.getTime(c) end }) do
    local ok, v = pcall(f)
    if ok and type(v) == "number" then readClock = f; break end
  end
end)
local function fadeTo(fn, kind, x, y)
  if not fade then fade = { t = 0, fn = fn, kind = kind or "iris", x = x or 128, y = y or 96 } end
end

-- gerador de salas (igual ao jogo HTML)
local function buildRoom(arch, d, W, variant)
  local g = {}
  for y = 0, GH - 1 do g[y] = {} for x = 0, GW - 1 do g[y][x] = "." end end
  local function set(x, y, ch) if y >= 0 and y < GH and x >= 0 and x < GW then g[y][x] = ch end end
  local function fill(x, y, w, h, ch) for j = y, y + h - 1 do for i = x, x + w - 1 do set(i, j, ch) end end end
  local raw, off, ps, mp, wind = SETS[arch], OFFS[variant + 1], {}, {}, 0
  for i = 0, 5 do
    local q = raw[i + 1]
    ps[i] = { max(0, min(GW - q[3], q[1] + (off[i + 1] or 0))), q[2], q[3] }
  end
  for i = 0, 5 do
    local q = ps[i]
    local ch = "#"
    if (arch == "gelo" or W == 2 or W == 3) and i > 0 then ch = "i"
    elseif (arch == "rachado" or W == 1 or W == 3) and i % 2 == 1 then ch = "c" end
    if not (arch == "movel" and i == 3) then fill(q[1], q[2], q[3], 1, ch) end
    if (arch == "escada" and (i == 1 or i == 4)) or (arch == "poco" and i == 3) or (arch == "gelo" and i == 2) then set(q[1] + 2, q[2] - 1, "S") end
    if arch == "vao" and (i == 1 or i == 4) then set(q[1] + floor(q[3] / 2), q[2] - 3, "o") end
    if W ~= 0 then
      if arch == "laminas" and i > 0 and i < 6 then
        for x = q[1] + 3, q[1] + q[3] - 3, 2 do set(x, q[2] - 1, "^") end
      elseif arch == "poco" and i == 2 then
        for x = q[1] + 2, q[1] + q[3] - 3, 2 do set(x, q[2] - 1, "^") end
      elseif arch == "vao" and (i == 1 or i == 4) then
        set(q[1] + q[3] - 2, q[2] - 1, "^")
      end
    end
  end
  if arch == "escada" or arch == "poco" then fill(29, 27, 2, 4, "#"); fill(1, 17, 2, 4, "#") end
  if arch == "vao" then fill(12, 22, 8, 2, "b"); set(6, 27, "o"); set(25, 17, "o") end
  if arch == "vento" then wind = 0.026 + d * 0.004 end
  if W == 2 then wind = 0.026 + d * 0.004 end
  if W == 1 then fill(14, 26, 2, 5, "b"); fill(26, 16, 2, 4, "b") end
  if W == 3 then
    wind = 0.030 + d * 0.006
    fill(14, 26, 2, 4, "b"); fill(22, 12, 2, 4, "b")
    set(ps[1][1] + 2, ps[1][2] - 1, "S")
    set(ps[3][1] + floor(ps[3][3] / 2), ps[3][2] - 3, "o")
    for _, i in ipairs({ 2, 4 }) do
      local q = ps[i]
      for x = q[1] + 3, q[1] + q[3] - 3, 3 do set(x, q[2] - 1, "^") end
    end
  end
  if arch == "movel" then
    mp[#mp + 1] = { cx = 112, cy = 216, ax = 42, ay = 0, sp = 0.02, ph = 0, w = 24 }
    mp[#mp + 1] = { cx = 112, cy = 160, ax = 34, ay = 0, sp = 0.018, ph = 3, w = 24 }
  end
  if arch == "rachado" then set(14, 22, "o") end
  -- mola no comeco = atalho; cristal no alto = dash extra
  set(ps[0][1] + ps[0][3] - 2, ps[0][2] - 1, "S")
  if W > 0 then set(floor((ps[3][1] + ps[4][1] + ps[4][3]) / 2), ps[4][2] + 1, "o") end
  local s, e, bp = ps[0], ps[5], ps[3]
  set(s[1] + 2, s[2] - 1, "P")
  set(e[1] + floor(e[3] / 2), e[2] - 1, "G")
  set(bp[1] + floor(bp[3] / 2), bp[2] - 3, "*")

  local R = { grid = g, mp = mp, wind = wind, cr = {}, crMap = {}, cry = {}, spr = {}, ber = {}, tick = 0, bObj = {}, bMini = {} }
  for y = 0, GH - 1 do
    for x = 0, GW - 1 do
      local ch = g[y][x]
      if ch == "P" then R.start = { x = x * 8 + 1, y = y * 8 }; g[y][x] = "."
      elseif ch == "G" then R.goal = { x = x * 8, y = y * 8 }; g[y][x] = "."
      elseif ch == "c" then local o = { x = x, y = y, s = 0, t = 0, sh = 0 }; R.cr[#R.cr + 1] = o; R.crMap[y * GW + x] = o
      elseif ch == "o" then R.cry[#R.cry + 1] = { x = x * 8, y = y * 8, t = 0 }
      elseif ch == "*" then R.ber[#R.ber + 1] = { x = x * 8, y = y * 8, k = x .. "_" .. y }; g[y][x] = "."
      elseif ch == "S" then R.spr[#R.spr + 1] = { x = x * 8, y = y * 8, a = 0 }; g[y][x] = "." end
    end
  end
  for _, m in ipairs(mp) do m.x = round(m.cx + sin(m.ph) * m.ax); m.y = round(m.cy + cos(m.ph) * m.ay) end
  return R
end

-- ---------- canvases (montados 1 vez por sala) ----------
local function isRock(ch) return ch == "#" or ch == "i" or ch == "b" or ch == "c" end
local function tileObj(cv, px, py, col, row)
  local o = Canvas.newImage(px, py, TILES, col * TS, row * TS, TS, TS)
  Canvas.add(cv, o)
  return o
end
local function hideObj(o) pcall(Canvas.setAttr, o, ATTR_X1, -999) end

local bgImg, bgImgW
local function worldImg(wi)  -- so 1 fundo na VRAM por vez
  if bgImgW ~= wi then
    if bgImg then pcall(Image.destroy, bgImg); bgImg = nil end
    bgImg, bgImgW = loadImg("bg" .. wi .. ".png", true), wi
  end
  return bgImg
end

local function makeBg(wi)
  -- 2 camadas de retangulos (paralaxe), poucos objetos para o DSi
  local w, bg = WORLDS[wi], { far = {}, near = {}, wi = wi }
  local far, near = hex(w.far[1]), hex(w.far[2])
  local acc = hex(w.acc)
  local layer = bg.far
  local function add(x0, y0, x1, y1, c) layer[#layer + 1] = { x0, y0, x1, y1, c } end
  local function peak(x, top, hw, c, cap)  -- montanha em degraus
    for k = 1, 4 do
      local half, y = floor(hw * k / 4), top + (k - 1) * 14
      add(x - half, y, x + half, k == 4 and 340 or y + 14, (k == 1 and cap) or c)
    end
  end
  local function stars(n)
    for i = 1, n do
      local x, y, s = (i * 53) % 268, (i * 37) % 190, (i % 6 == 0) and 2 or 1
      add(x, y, x + s, y + s, (i % 3 == 0) and WHITE or GREY)
    end
  end
  local function disc(x, y, r, c)  -- circulo aproximado com 3 faixas
    local a, b = floor(r * 0.45), floor(r * 0.8)
    add(x - a, y - r, x + a, y + r, c); add(x - b, y - b, x + b, y + b, c); add(x - r, y - a, x + r, y + a, c)
  end
  if w.stars then stars(wi == 4 and 36 or 22) end
  if wi == 1 then
    disc(190, 62, 26, hex("ff9a5a")); disc(190, 62, 17, hex("ffe0a0"))
    peak(50, 104, 80, far); peak(150, 128, 72, far); peak(240, 96, 70, far)
    layer = bg.near
    local dark = hex("241238")
    for i = 0, 8 do
      local x, t = i * 34 + 4, 176 + (i * 29) % 38
      add(x - 4, t, x + 4, t + 14, dark); add(x - 9, t + 14, x + 9, t + 32, dark); add(x - 14, t + 32, x + 14, t + 54, dark)
    end
    add(0, 250, 300, 340, dark)
  elseif wi == 2 then
    for i = 0, 11 do
      local x, h = i * 24, 18 + (i * 17) % 38
      add(x, 0, x + 16, floor(h * 0.5), near); add(x + 4, floor(h * 0.5), x + 12, h, near); add(x + 7, h, x + 9, h + 8, far)
    end
    peak(40, 150, 56, far); peak(170, 134, 64, far); peak(262, 164, 46, far)
    layer = bg.near
    for i, x in ipairs({ 30, 112, 196, 270 }) do
      local t = 180 + (i * 23) % 40
      add(x - 8, t + 10, x + 8, 340, hex("1f7fa8")); add(x - 4, t, x + 4, t + 10, acc); add(x - 3, t + 12, x - 1, t + 60, hex("bff6ff"))
    end
    add(0, 268, 300, 340, near)
  elseif wi == 3 then
    for b, col in ipairs({ hex("5fffb0"), hex("6fe0ff"), hex("c78bff") }) do
      for i = 0, 13 do local x, y = i * 20, 14 + b * 18 + floor(sin(i * 0.7 + b) * 9); add(x, y, x + 20, y + 4, col) end
    end
    peak(45, 112, 76, hex("7aa8d0"), WHITE); peak(155, 94, 82, hex("6a98c0"), WHITE); peak(252, 124, 68, hex("7aa8d0"), WHITE)
    layer = bg.near
    peak(100, 204, 90, hex("a8cce8"), WHITE); peak(240, 218, 80, hex("a8cce8"), WHITE)
    add(0, 262, 300, 340, hex("c8e4f8"))
  elseif wi == 4 then
    disc(200, 48, 24, hex("c8402a")); disc(194, 42, 11, hex("e8603a"))
    disc(64, 84, 20, hex("7a3aaa")); add(24, 82, 104, 85, hex("b48ae0"))
    peak(70, 156, 70, far); peak(200, 138, 84, far)
    layer = bg.near
    for i = 0, 7 do local x, t = i * 42, 210 + (i * 31) % 44; add(x, t, x + 26, 340, near); add(x + 8, t - 16, x + 18, t, near); add(x + 11, t + 8, x + 13, t + 11, acc) end
  elseif wi == 5 then
    disc(212, 44, 18, hex("fff2b0"))
    for i = 0, 5 do
      local x, y = i * 52, 70 + (i * 37) % 70
      add(x, y, x + 40, y + 10, hex("e0f0ff")); add(x + 8, y - 8, x + 30, y, WHITE)
    end
    for i = 0, 7 do local x, t = i * 38, 150 + (i * 29) % 50; add(x, t, x + 24, 340, far); add(x + 5, t - 10, x + 19, t, far) end
    layer = bg.near
    for i, x in ipairs({ 16, 110, 206 }) do
      local y = 186 + (i * 31) % 52
      add(x, y, x + 54, y + 6, hex("6fd36b")); add(x + 5, y + 6, x + 49, y + 16, hex("8a6248")); add(x + 16, y + 16, x + 38, y + 26, hex("6a4a38"))
      add(x + 20, y - 18, x + 32, y, hex("e8d8c8")); add(x + 17, y - 23, x + 35, y - 18, hex("d85a5a"))
    end
  else
    for b, col in ipairs({ hex("4a2080"), hex("7a1a5a") }) do
      for i = 0, 13 do local x, y = i * 20, 30 + b * 44 + floor(sin(i * 0.6 + b * 2) * 16); add(x, y, x + 20, y + 12, col) end
    end
    disc(130, 82, 30, hex("c8402a")); disc(130, 82, 19, hex("ffb030")); disc(130, 82, 8, hex("fff6c0"))
    add(70, 81, 190, 83, acc); add(129, 30, 131, 134, acc)
    layer = bg.near
    for i = 0, 8 do local x, t = i * 34, 188 + (i * 41) % 60; add(x, t, x + 22, 340, far); add(x + 7, t - 18, x + 15, t, far); add(x + 10, t - 18, x + 12, t - 12, acc) end
  end
  return bg
end

drawBg = function(bg, ox, oy)
  local img = worldImg(bg.wi)
  if img then  -- so os 256x192 visiveis do PNG
    local x = floor(ox * 2) % 256
    local y = min(64, floor(oy * 0.7))
    screen.blit(SCREEN_UP, 0, 0, img, x, y, 256 - x, 192)
    if x > 0 then screen.blit(SCREEN_UP, 256 - x, 0, img, 0, y, x, 192) end
    return
  end
  -- sem PNG: ceu + silhuetas simples
  local w = WORLDS[bg.wi] or WORLDS[6]
  local c1, c2 = hex(w.sky[1]), hex(w.sky[2])
  screen.drawGradientRect(SCREEN_UP, 0, 0, 256, 192, c1, c1, c2, c2)
  for i = 1, #(bg.far or {}) do
    local r = bg.far[i]
    local y0, y1 = max(0, r[2] - floor(oy * 0.5)), min(192, r[4] - floor(oy * 0.5))
    if y1 > y0 then screen.drawFillRect(SCREEN_UP, max(0, r[1]), y0, min(256, r[3]), y1, r[5]) end
  end
end

-- ---------- sala pronta (sem Canvas) ----------
local function buildCanvases()
  local wr = S.w - 1
  L.rows, L.mini = {}, {}
  for y = 0, GH - 1 do L.rows[y] = {} end
  local function put(x, y, col, row)
    local t = { x = x, px = x * TS, u = col * TS, v = row * TS }
    local r = L.rows[y]; r[#r + 1] = t
    return t
  end
  local iceC = hex("8fd0ee")
  for y = 0, GH - 1 do
    local last
    for x = 0, GW - 1 do
      local ch = L.grid[y][x]
      local up = y > 0 and L.grid[y - 1][x] or "."
      if ch == "#" then put(x, y, isRock(up) and 1 or 0, wr)
      elseif ch == "i" then put(x, y, isRock(up) and 3 or 2, wr)
      elseif ch == "b" then put(x, y, 4, wr).b = true
      elseif ch == "^" then put(x, y, 6, wr)
      elseif ch == "c" then put(x, y, 5, wr).cr = L.crMap[y * GW + x] end
      -- minimapa: junta blocos vizinhos em um retangulo so
      if ch == "#" or ch == "i" or ch == "c" then
        local c = ch == "i" and iceC or (ch == "c" and CRACK or WHITE)
        if last and last[5] == c and last[3] == 182 + x * 2 then last[3] = last[3] + 2
        else last = { 182 + x * 2, 30 + y * 2, 184 + x * 2, 32 + y * 2, c }; L.mini[#L.mini + 1] = last end
      end
    end
  end
end

local function freeCanvases() end

-- ---------- inimigos (estilo Sonic: pule em cima) ----------
local foeImg
local bossImg, fxImg, rayImg
local bossMode, ending, introSeen = false, false, false
local startCut, cutUpdate, cutDraw
local boss, fxs, shake = nil, {}, 0
local function img(n) return loadImg(n, true) or false end
-- desenha um pedaco da folha recortando nas bordas da tela
local function clip(im, x, y, u, v, w, h)
  if x < 0 then u, w, x = u - x, w + x, 0 end
  if y < 0 then v, h, y = v - y, h + y, 0 end
  w, h = min(w, 256 - x), min(h, 192 - y)
  if w > 0 and h > 0 then screen.blit(SCREEN_UP, x, y, im, u, v, w, h) end
end
local function boom(x, y, sk)  -- x,y logicos
  if #fxs >= 10 then table.remove(fxs, 1) end
  fxs[#fxs + 1] = { x = x * Z, y = y * Z, t = 0 }
  shake = max(shake, sk or 6)
end

local function arena()  -- 6-4: sala do chefe
  for y = 0, GH - 1 do
    for x = 0, GW - 1 do
      L.grid[y][x] = (y >= 36 or x == 0 or x == GW - 1 or (y == 30 and (x < 6 or x > 25))) and "#" or "."
    end
  end
  L.spr, L.cry, L.ber, L.wind = {}, {}, {}, 0
  -- duas plataformas voadoras: suba nelas para escapar do raio
  L.mp = { { cx = 58, cy = 258, ax = 26, ay = 3, sp = 0.025, ph = 0, w = 24, x = 58, y = 261 },
           { cx = 174, cy = 258, ax = 26, ay = 3, sp = 0.025, ph = 3.14, w = 24, x = 174, y = 255 } }
  L.start = { x = 32, y = 280 }
  P.x, P.y = 32, 280
  buildCanvases()  -- sem isto a tela mostraria o mapa antigo
  for y = 0, GH - 1 do
    for _, t in ipairs(L.rows[y]) do
      local col = (t.x == 0 or t.x == GW - 1) and 2 or (y == 30 and 3 or (y == 36 and 0 or 1))
      t.u, t.v = col * TS, 10 * TS
    end
  end
  for y = 38, GH - 1 do L.rows[y] = {} end
  L.mini = { { 182, 102, 246, 106, WHITE }, { 182, 30, 184, 102, WHITE }, { 244, 30, 246, 102, WHITE } }
  L.goal = { x = -200, y = -200 }  -- a saida aparece quando o chefe cai
  boss = { x = 200, y = 288, d = -1, st = "wait", t = 0, n = 0, vx = 0, vy = 0, hp = 5, inv = 0, php = 3, pinv = 60, die = 0 }
end

local function spawnFoes()
  foeImg = foeImg or img("inimigos.png")  -- cada uma carrega uma vez so
  bossImg = bossImg or img("chefe.png")
  fxImg = fxImg or img("fx.png")
  rayImg = rayImg or img("raio.png")
  boss, fxs, shake, L.foes = nil, {}, 0, {}
  if bossMode then arena(); return end
  local runs = {}
  local sr, gr = floor((L.start.y + 8) / 8), floor((L.goal.y + 8) / 8)
  local function air(x, y) return y >= 0 and L.grid[y][x] == "." end
  local function busy(x0, x1, y)  -- mola, cristal ou morango no caminho
    for _, list in ipairs({ L.spr, L.cry, L.ber }) do
      for _, e in ipairs(list) do
        if e.x > x0 - 8 and e.x < x1 and e.y > y - 28 and e.y < y then return true end
      end
    end
  end
  for y = 4, GH - 1 do
    local x0
    for x = 0, GW do
      local c = x < GW and L.grid[y][x]
      if (c == "#" or c == "i") and air(x, y - 1) and air(x, y - 2) then x0 = x0 or x
      elseif x0 then
        if x - x0 >= 6 and math.abs(y - sr) > 2 and math.abs(y - gr) > 1 and not busy(x0 * 8, x * 8, y * 8) then
          runs[#runs + 1] = { x0 * 8, x * 8, y * 8 }
        end
        x0 = nil
      end
    end
  end
  local n = min(3, #runs)
  for i = 1, n do
    local r = runs[1 + floor((i - 1) * #runs / n)]
    local fly = (i == 2) and air(floor(r[1] / 8) + 2, floor(r[3] / 8) - 3)
    local y = r[3] - (fly and 18 or 32 / 3)  -- logico; na tela vira 16x16
    L.foes[i] = { x = r[1] + 4, x0 = r[1], x1 = r[2] - 11, y = y, by = y, d = 1, fly = fly }
  end
end

local function stompBounce(jh)
  P.vy = jh and K.JUMP or -3.2; P.jf = jh and true or false; P.dash = 1; P.ry = 0
end

-- raposa de metal: x = centro, y = pes (logico)
local function go(state) boss.st, boss.t = state, 0 end
local BOSS_MOVES = { "run", "beam", "jump", "run", "jump", "beam" }
local function updateBoss(jh)
  local b = boss
  if b.die > 0 then
    b.die = b.die + 1
    if b.die % 8 == 0 then boom(b.x + (b.die * 7) % 24 - 12, b.y - (b.die * 5) % 20, 5) end
    if b.die > 90 then boss = nil; ending = true end
    return
  end
  b.t = b.t + 1
  if b.inv > 0 then b.inv = b.inv - 1 end
  if b.pinv > 0 then b.pinv = b.pinv - 1 end
  local rage = 5 - b.hp  -- fica mais rapido a cada golpe
  if b.st == "wait" then
    b.d = P.x + 3 < b.x and -1 or 1
    if b.t > 45 - rage * 6 then
      b.n = b.n % #BOSS_MOVES + 1
      local m = BOSS_MOVES[b.n]
      b.d = b.x > 128 and -1 or 1  -- corre/pula para o outro lado
      if m == "jump" then b.vy, b.vx = -5.2, ((b.d < 0 and 36 or 220) - b.x) / 40 end
      if m == "beam" then b.d = P.x + 3 < b.x and -1 or 1 end
      go(m)
    end
  elseif b.st == "run" then
    if b.t > 20 then b.x = b.x + b.d * (2.3 + rage * 0.2) end  -- 20 quadros de aviso
    if (b.d < 0 and b.x <= 24) or (b.d > 0 and b.x >= 232) then b.x = b.d < 0 and 24 or 232; go("wait") end
  elseif b.st == "jump" then
    b.x, b.y, b.vy = b.x + b.vx, b.y + b.vy, b.vy + 0.26
    if b.y >= 288 then b.y = 288; boom(b.x, b.y, 8); go("wait") end
  elseif b.t > 75 then go("wait")  -- beam: 45 carregando, 30 disparando
  end
  local px, pb = P.x + 3, P.y + 8  -- centro e pes da raposa
  -- raio: faixa baixa na frente dele, pule por cima
  if b.st == "beam" and b.t > 45 and b.pinv == 0 and (px - b.x) * b.d > 8 and pb > b.y - 12 and P.y < b.y - 4 then
    b.php, b.pinv = b.php - 1, 80; P.vx, P.vy = b.d * 2, -3; boom(px, P.y + 4, 8)
  end
  if math.abs(px - b.x) < 10 and pb > b.y - 17 and P.y < b.y then
    if P.vy > 0 and pb <= b.y - 8 then  -- por cima: dano no chefe
      stompBounce(jh); P.vx = px < b.x and -1.5 or 1.5
      if b.inv == 0 then
        b.hp, b.inv = b.hp - 1, 60; boom(b.x, b.y - 14, 12)
        if b.hp == 0 then b.die = 1 end
        return "stomp"
      end
    elseif b.pinv == 0 and b.inv == 0 then  -- de frente: dano em voce
      b.php, b.pinv = b.php - 1, 80; P.vx, P.vy = (px < b.x and -2.5 or 2.5), -3; boom(px, P.y + 4, 8)
    end
  end
  if b.php <= 0 then return "die" end
end

local function updateFoes(jh)  -- devolve: "die", "stomp" ou nil
  if boss then return updateBoss(jh) end
  local res
  for i = 1, #L.foes do
    local e = L.foes[i]
    if not e.dead then
      e.x = e.x + e.d * (e.fly and 0.6 or 0.35)
      if e.x >= e.x1 then e.x, e.d = e.x1, -1 elseif e.x <= e.x0 then e.x, e.d = e.x0, 1 end
      if e.fly then e.y = e.by + sin(L.tick * 0.08) * 4 end
      local top, bot = e.y + (e.fly and 1.5 or 3), e.y + (e.fly and 9 or 10.6)
      if P.x + 6 > e.x + 1.5 and P.x < e.x + 9 and P.y + 8 > top and P.y < bot then
        if P.dt > 0 then e.dead = true; res = "stomp"
        elseif P.vy > 0 and P.y + 8 <= top + 5 then e.dead = true; res = "stomp"; stompBounce(jh)
        else return "die" end
        boom(e.x + 5, e.y + 6)
      end
    end
  end
  return res
end

local AMB = { hex("fff6a0"), hex("7df9ff"), hex("ffffff"), hex("d9d4ff"), hex("ff9ac0"), hex("ff8de1"), hex("ff8a2a") }
local BG_BOSS = { wi = 7 }
local function ambient(wi, t, cx, cy)
  local c, fill = AMB[wi], screen.drawFillRect
  local vx = (wi == 3 and 0.7) or (wi == 5 and 0.5) or 0.08
  local vy = (wi == 3 and 0.6) or (wi == 5 and 0.25) or ((wi >= 6) and -0.5) or 0.05
  for i = 1, 12 do
    local x = floor(i * 83 + t * vx * (1 + i % 3 * 0.4) - cx * 0.4 + sin(t * 0.04 + i) * 6) % 254
    local y = floor(i * 47 + t * vy * (1 + i % 2 * 0.5) - cy * 0.4 + sin(t * 0.03 + i * 2) * 4) % 188
    local k = (floor(t / 12) + i) % 6
    if k > 0 then
      local z = (i % 4 == 0) and 3 or 2
      fill(SCREEN_UP, x, y, x + z, y + z, c)
    end
  end
end

local function drawFoes(cx, cy)
  local f = floor(L.tick / 8) % 2
  for i = 1, #L.foes do
    local e = L.foes[i]
    if not e.dead then
      local x, y = floor(e.x * Z) - cx, floor(e.y * Z) - cy  -- logico -> tela
      if foeImg then clip(foeImg, x, y, (e.fly and 32 or 0) + f * 16, e.d > 0 and 0 or 16, 16, 16)
      elseif x > 0 and x < 240 and y > 0 and y < 176 then rect(SCREEN_UP, x + 2, y + 4, x + 14, y + 15, RED) end
    end
  end
  local b = boss
  if b then
    local x, y = floor(b.x * Z) - cx, floor(b.y * Z) - cy
    local beam = b.st == "beam" and b.die == 0
    if b.inv % 6 < 3 or b.die > 0 then
      local fr = 0
      if b.die > 0 or b.inv > 45 then fr = 7
      elseif beam then fr = b.t > 45 and 6 or 5
      elseif b.st == "jump" then fr = b.vy < 0 and 3 or 4
      elseif b.st == "run" and b.t > 20 then fr = 1 + floor(b.t / 5) % 2 end
      if bossImg then clip(bossImg, x - 16, y - 31, fr * 32, b.d > 0 and 0 or 32, 32, 32)
      else clip(TILES, x - 6, y - 12, 0, 0, TS, TS) end
    end
    if beam then
      local m, ry, f = x + b.d * 12, y - 11, floor(b.t / 3) % 2
      if b.t > 45 then  -- raio: segmentos repetidos ate a borda
        if rayImg then
          local q = m
          while (b.d > 0 and q < 256) or (b.d < 0 and q > 0) do
            clip(rayImg, b.d > 0 and q or q - 32, ry - 8, f * 32, 0, 32, 16)
            q = q + b.d * 32
          end
          clip(rayImg, m - 8, ry - 8, f * 16, 16, 16, 16)
        end
      elseif b.t % 8 < 4 and ry > 0 and ry < 190 then  -- mira: aviso
        local a, z = b.d > 0 and m or 0, b.d > 0 and 256 or m
        a, z = max(0, a), min(256, z)
        if z > a then rect(SCREEN_UP, a, ry, z, ry + 1, RED) end
      end
    end
    for i = 1, 3 do rect(SCREEN_UP, i * 12 - 6, 6, i * 12 + 3, 13, i <= b.php and ORANGE or PANEL) end
    for i = 1, 5 do rect(SCREEN_UP, 178 + i * 12, 6, 187 + i * 12, 13, i <= b.hp and RED or PANEL) end
  end
  for i = #fxs, 1, -1 do
    local q = fxs[i]
    if fxImg then clip(fxImg, floor(q.x) - cx - 8, floor(q.y) - cy - 8, floor(q.t / 4) * 16, 0, 16, 16) end
    q.t = q.t + 1
    if q.t >= 16 then table.remove(fxs, i) end
  end
end

-- ---------- colisao ----------
local function sol(tx, ty)
  if tx < 0 or tx >= GW then return true end
  if ty < 0 or ty >= GH then return false end
  local ch = L.grid[ty][tx]
  if ch == "#" or ch == "i" or ch == "b" then return true end
  if ch == "c" then local o = L.crMap[ty * GW + tx]; return (not o) or o.s < 2 end
  return false
end
local function hit(x, y)
  for ty = floor(y / 8), floor((y + 7) / 8) do
    for tx = floor(x / 8), floor((x + 5) / 8) do
      if sol(tx, ty) then return true end
    end
  end
  for _, m in ipairs(L.mp) do
    if x + 6 > m.x and x < m.x + m.w and y + 8 > m.y and y < m.y + 8 then return true end
  end
  return false
end
local function mvX(a)
  P.rx = P.rx + a
  local m = round(P.rx); P.rx = P.rx - m
  local s = sign(m)
  while m ~= 0 do
    if not hit(P.x + s, P.y) then P.x = P.x + s; m = m - s
    else P.vx = 0; P.rx = 0; break end
  end
end
local function mvY(a)
  P.ry = P.ry + a
  local m = round(P.ry); P.ry = P.ry - m
  local s = sign(m)
  while m ~= 0 do
    if not hit(P.x, P.y + s) then P.y = P.y + s; m = m - s
    else
      local ok = false
      if s < 0 then
        for _, n in ipairs({ 1, -1, 2, -2 }) do
          if not hit(P.x + n, P.y - 1) then P.x = P.x + n; ok = true; break end
        end
      end
      if not ok then P.vy = 0; P.ry = 0; break end
    end
  end
end
local function tileAt(tx, ty) local r = L.grid[ty]; return r and r[tx] or "." end

-- ---------- fisica (portada do original) ----------
local function step(mx, my, jh, pj, pd)
  local ev = {}
  L.tick = L.tick + 1
  for _, m in ipairs(L.mp) do
    local ox, oy = m.x, m.y
    local rid = P.vy >= 0 and P.x + 6 > ox and P.x < ox + m.w and P.y + 8 == oy
    m.x = round(m.cx + sin(L.tick * m.sp + m.ph) * m.ax)
    m.y = round(m.cy + cos(L.tick * m.sp + m.ph) * m.ay)
    local dx, dy = m.x - ox, m.y - oy
    if rid then
      P.y = m.y - 8
      if dx ~= 0 and not hit(P.x + dx, P.y) then P.x = P.x + dx end
    elseif P.x + 6 > m.x and P.x < m.x + m.w and P.y + 8 > m.y and P.y < m.y + 8 then
      if dy <= 0 and not hit(P.x, m.y - 8) then P.y = m.y - 8
      elseif not hit(P.x + dx, P.y) then P.x = P.x + dx
      else ev.dead = true; return ev end
    end
  end

  P.onG = P.vy >= 0 and hit(P.x, P.y + 1)
  P.wall = hit(P.x + 2, P.y) and 1 or (hit(P.x - 2, P.y) and -1 or 0)
  if P.onG then P.coy = 8; P.jf = false; if P.dt == 0 then P.dash = 1 end else P.coy = P.coy - 1 end
  if pj then P.buf = 8 else P.buf = P.buf - 1 end
  if P.lock > 0 then P.lock = P.lock - 1 end
  if P.dc > 0 then P.dc = P.dc - 1 end
  if mx ~= 0 and P.dt == 0 then P.dir = mx end
  local ice = P.onG and tileAt(floor((P.x + 3) / 8), floor((P.y + 8) / 8)) == "i"

  if pd and P.dash == 1 and P.dt == 0 and P.dc == 0 then
    local dx, dy = mx, my
    if dx == 0 and dy == 0 then dx = P.dir end
    local n = sqrt(dx * dx + dy * dy)
    P.dx = dx / n; P.dy = dy / n; P.dt = K.DASHT; P.dash = 0; P.dc = K.DASHCD
    if dx ~= 0 then P.dir = sign(dx) end
    ev.dashed = true
  end

  if P.dt > 0 then
    for ty = floor((P.y - 2) / 8), floor((P.y + 9) / 8) do
      for tx = floor((P.x - 2) / 8), floor((P.x + 7) / 8) do
        if ty >= 0 and ty < GH and tx >= 0 and tx < GW and L.grid[ty][tx] == "b" then
          L.grid[ty][tx] = "."; ev.broke = true
          local k = ty * GW + tx
          if L.bObj[k] then hideObj(L.bObj[k]) end
          if L.bMini[k] then hideObj(L.bMini[k]) end
        end
      end
    end
    P.dt = P.dt - 1
    P.vx = P.dx * K.DASHV; P.vy = P.dy * K.DASHV
    if P.dt == 0 then
      P.vx = P.dx * 2.2
      P.vy = (P.dy < 0 and -2) or (P.dy > 0 and 2) or 0
    end
  else
    local acc = P.onG and (ice and 0.06 or K.ACC) or K.AACC
    if P.lock > 0 then acc = acc * 0.35 end
    local fr = P.onG and (ice and 0.028 or K.FRIC) or K.AFRIC
    if mx ~= 0 then
      local fast = abs(P.vx) > K.WALK and sign(P.vx) == mx
      P.vx = P.vx + max(-acc, min(acc, mx * K.WALK - P.vx)) * (fast and 0.2 or 1)
    elseif P.vx < 0 then P.vx = min(P.vx + fr, 0)
    else P.vx = max(P.vx - fr, 0) end
    if not P.onG and L.wind ~= 0 then P.vx = P.vx + L.wind end

    local sl = (not P.onG) and P.wall ~= 0 and mx == P.wall and P.vy > 0
    P.sl = sl
    local gr = K.GRAV
    if jh and abs(P.vy) < 1.25 then gr = gr * 0.5 end
    P.vy = min(P.vy + gr, sl and 0.9 or K.MAXVY)
    if not jh and P.jf and P.vy < -2 then P.vy = -1.7 end

    if P.buf > 0 then
      if P.coy > 0 then
        P.vy = K.JUMP; P.jf = true; P.coy = 0; P.buf = 0; P.ry = 0; ev.jumped = true
      elseif P.wall ~= 0 then
        P.vy = K.WJ; P.vx = -P.wall * 2.2; P.dir = -P.wall; P.lock = 10; P.jf = true; P.buf = 0; ev.wjump = true
      end
    end
  end

  local pv0 = P.vy
  mvX(P.vx); mvY(P.vy)
  if pv0 > 1.8 and P.vy == 0 and hit(P.x, P.y + 1) then ev.landed = true end
  if P.y < -40 then P.y = -40; P.vy = 0 end
  if P.y > GH * 8 + 8 then ev.dead = true; return ev end

  if hit(P.x, P.y + 1) then
    for tx = floor(P.x / 8), floor((P.x + 5) / 8) do
      local o = L.crMap[floor((P.y + 8) / 8) * GW + tx]
      if o and o.s == 0 then o.s = 1; o.t = 0 end
    end
  end
  for _, o in ipairs(L.cr) do
    if o.s == 1 then
      o.t = o.t + 1
      if o.t > 20 then o.s = 2; o.t = 0; if o.obj then hideObj(o.obj) end end
    elseif o.s == 2 then
      o.t = o.t + 1
      if o.t > 150 then
        local X, Y = o.x * 8, o.y * 8
        if not (P.x + 6 > X and P.x < X + 8 and P.y + 8 > Y and P.y < Y + 8) then
          o.s = 0; o.t = 0
          if o.obj then pcall(Canvas.setAttr, o.obj, ATTR_X1, o.x * TS) end
        end
      end
    end
  end
  for _, s in ipairs(L.spr) do
    if s.a > 0 then s.a = s.a - 1 end
    if P.vy >= 0 and P.x + 6 > s.x and P.x < s.x + 8 and P.y + 8 > s.y + 3 and P.y < s.y + 8 then
      P.vy = K.SPRING; P.jf = false; P.dash = 1; P.coy = 0; s.a = 10; P.ry = 0; ev.spr = true
    end
  end
  for _, k in ipairs(L.cry) do
    if k.t > 0 then
      k.t = k.t + 1
      if k.t > 150 then k.t = 0 end
    elseif abs(P.x + 3 - (k.x + 4)) < 8 and abs(P.y + 4 - (k.y + 4)) < 8 then
      k.t = 1; P.dash = 1; ev.cry = true
    end
  end
  for ty = floor(P.y / 8), floor((P.y + 7) / 8) do
    for tx = floor(P.x / 8), floor((P.x + 5) / 8) do
      if tileAt(tx, ty) == "^" and P.x + 6 > tx * 8 + 1 and P.x < tx * 8 + 7 and P.y + 8 > ty * 8 + 4 and P.y < ty * 8 + 8 then
        ev.dead = true; return ev
      end
    end
  end
  return ev
end

-- ---------- fluxo ----------
local st = "title"
local stT = 0
local sel = { w = 1, f = 1 }
local menuSel = 1
local banT = 0

local function burst(x, y, n, c, spd)   -- x,y em pixels da tela-mundo (zoom ja aplicado)
  for i = 1, n do
    if #parts >= 24 then break end
    local a = i / n * 6.283
    parts[#parts + 1] = { x = x, y = y, vx = cos(a) * spd, vy = sin(a) * spd, l = 18, c = c }
  end
end

local function camTarget()
  local tx = max(0, min(MAXCX, P.x * Z + 4 - 128 + P.dir * 14))
  local focus = CAM_FOCUS_Y
  if P.vy < -0.3 then focus = focus + CAM_LOOK_UP
  elseif P.vy > 1.2 then focus = focus - CAM_LOOK_DOWN end
  local ty = max(0, min(MAXCY, P.y * Z + 8 - focus))
  return tx, ty
end

local function loadRoom()
  freeCanvases()
  skyTop, skyBot, accC = nil, nil, nil
  local plan = PLANS[S.w][S.f]
  L = buildRoom(plan[1], plan[2], S.w - 1, ((S.w - 1) * 4 + (S.f - 1)) % 3)
  P = { x = L.start.x, y = L.start.y, vx = 0, vy = 0, rx = 0, ry = 0, dir = 1, dash = 1, dt = 0, dx = 1, dy = 0,
    dc = 0, coy = 0, buf = 0, lock = 0, jf = false, onG = false, wall = 0, sl = false }
  local w = WORLDS[S.w]
  skyTop, skyBot, accC = hex(w.sky[1]), hex(w.sky[2]), hex(w.acc)
  buildCanvases()
  spawnFoes()
  if S.gotBerry then L.ber = {} end
  camX, camY = camTarget()
  parts = {}
end

local function startFase(w, f)
  bossMode = false
  S = { w = w, f = f, deaths = 0, frames = 0, berries = 0, gotBerry = false }
  loadRoom(); st = "play"; banT = 150
end

local function kill()
  for i = 1, #L.foes do L.foes[i].dead = false end
  if st ~= "play" then return end
  st = "dead"; stT = 0; S.deaths = S.deaths + 1; SV.deaths = SV.deaths + 1
  burst(P.x * Z + 6, P.y * Z + 8, 16, ORANGE, 3); sfx("death")
end

local function faseClear()
  local idx = (S.w - 1) * 4 + S.f
  if idx + 1 > SV.unlocked then SV.unlocked = min(24, idx + 1) end
  saveGame(); sfx("clear")
  st = "clear"; stT = 0
end

local function nextFase()
  local w, f = S.w, S.f + 1
  if f > 4 then
    w = w + 1
    f = 1
    if w > 6 then
      if not bossMode then  -- depois da ultima fase vem o chefe
        bossMode = true; loadRoom(); st = "play"; banT = 150
        return
      end
      freeCanvases()
      st = "win"
      stT = 0
      return
    end
    -- transicao entre mundos
    sel.w, sel.f = w, f
    st = "transition"
    stT = 0
    return
  end
  sel.w, sel.f = w, f
  startFase(w, f)
end

local function fmt(fr)
  local s = floor(fr / 60)
  return string.format("%d:%02d.%d", floor(s / 60), s % 60, floor((fr % 60) / 6))
end

-- ---------- toque ----------
local function inside(b) return Stylus.X >= b[1] and Stylus.X <= b[3] and Stylus.Y >= b[2] and Stylus.Y <= b[4] end
local SHADOW, ON1, ON2 = hex("07060f"), hex("ffd23f"), hex("ff8a2a")
local OFF1, OFF2, BG1, BG2, SCARF = hex("3a3270"), hex("221c48"), hex("2a2252"), hex("0b0918"), hex("19d3da")
local function grad(sc, x0, y0, x1, y1, c1, c2) screen.drawGradientRect(sc, x0, y0, x1, y1, c1, c1, c2, c2) end
local function drawBtn(b, label, on, locked)
  local x0, y0, x1, y1 = b[1], b[2], b[3], b[4]
  if on then y0, y1 = y0 - 1, y1 - 1 end
  rect(SCREEN_DOWN, x0 + 2, y0 + 3, x1 + 2, y1 + 3, SHADOW)
  if locked then grad(SCREEN_DOWN, x0, y0, x1, y1, hex("2a2840"), hex("18162a"))
  elseif on then grad(SCREEN_DOWN, x0, y0, x1, y1, ON1, ON2)
  else grad(SCREEN_DOWN, x0, y0, x1, y1, OFF1, OFF2) end
  screen.drawRect(SCREEN_DOWN, x0, y0, x1, y1, on and WHITE or hex("4a4290"))
  if not locked then screen.drawLine(SCREEN_DOWN, x0 + 1, y0 + 1, x1 - 1, y0 + 1, on and hex("fff4c0") or hex("5a52a8")) end
  screen.print(SCREEN_DOWN, floor((x0 + x1) / 2 - #label * 3), floor((y0 + y1) / 2) - 3, label, on and hex("2a1408") or (locked and GREY or WHITE))
end
local function bgDown(title)
  grad(SCREEN_DOWN, 0, 0, 255, 191, BG1, BG2)
  for i = 0, 15 do rect(SCREEN_DOWN, (i * 53 + floor(tick / 3)) % 256, (i * 29) % 190, (i * 53 + floor(tick / 3)) % 256, (i * 29) % 190, hex("4a4290")) end
  if title then
    rect(SCREEN_DOWN, 0, 0, 255, 17, SHADOW)
    rect(SCREEN_DOWN, 0, 18, 255, 19, SCARF)
    screen.print(SCREEN_DOWN, 128 - #title * 3, 5, title, ON1)
  end
end
local function padlock(sc, x, y)
  screen.drawRect(sc, x + 2, y, x + 6, y + 4, GREY)
  rect(sc, x, y + 4, x + 8, y + 10, GREY); rect(sc, x + 4, y + 6, x + 4, y + 8, SHADOW)
end
local menuBg = {}
local function getMenuBg(wi)
  if not menuBg[wi] then menuBg[wi] = makeBg(wi) end
  return menuBg[wi]
end
local function hasBerry(w, f)
  local pre = w .. "-" .. f .. "-"
  for k in pairs(SV.ber) do if k:sub(1, #pre) == pre then return true end end
  return false
end
local function countBerries()
  local n = 0
  for w = 1, 6 do for f = 1, 4 do if hasBerry(w, f) then n = n + 1 end end end
  return n
end
local BT_TITLE = { { 56, 34, 200, 56, "JOGAR" }, { 56, 62, 200, 84, "FASES" }, { 56, 90, 200, 112, "OPCOES" } }
local BT_OPT = { { 56, 44, 200, 66, "PORTUGUES" }, { 56, 72, 200, 94, "ENGLISH" }, { 56, 100, 200, 122, "ESPANOL" }, { 56, 140, 200, 162, "VOLTAR" } }
local BT_PAUSE = { { 48, 44, 208, 66, "CONTINUAR" }, { 48, 72, 208, 94, "REINICIAR SALA" }, { 48, 100, 208, 122, "VOLTAR AO MAPA" }, { 48, 128, 208, 150, "SOM" } }
local BT_PLAY = { { 8, 166, 96, 186 }, { 160, 166, 248, 186 } }
local BT_CLEAR = { 48, 140, 208, 166 }
local function worldBtn(i) local x = 8 + (i - 1) * 41; return { x, 26, x + 36, 50 } end
local function faseBtn(i) local y = 58 + (i - 1) * 26; return { 12, y, 244, y + 21 } end
local BT_GO, BT_BACK = { 12, 164, 124, 186 }, { 132, 164, 244, 186 }
local function unlockedIdx(w, f) return (w - 1) * 4 + f <= SV.unlocked end

-- ---------- um passo de jogo ----------
local function playStep(mx, my, jh, pj, pd)
  S.frames = S.frames + 1
  if banT > 0 then banT = banT - 1 end
  local ev = step(mx, my, jh, pj, pd)
  local cx, cy = P.x * Z + 6, P.y * Z + 8
  if ev.jumped then sfx("jump"); burst(cx, cy + 4, 4, GREY, 1) end
  if ev.wjump then sfx("walljump") end
  if ev.cry then sfx("crystal") end
  if ev.dashed then
      burst(cx, cy, 14, CYAN, 3.2)
      burst(cx, cy, 8, WHITE, 1.8)
      sfx("dash")
    end
  if ev.broke then burst(cx, cy, 8, CRACK, 2.5); sfx("brk") end
  if ev.spr then burst(cx, cy + 8, 6, YEL, 1.5); sfx("spring") end
  if ev.landed then burst(cx, cy + 8, 4, WHITE, 0.8) end
  if ev.dead then kill(); return false end
  local hitFoe = updateFoes(jh)
  if hitFoe == "die" then kill(); return false end
  if hitFoe then burst(cx, cy + 8, 8, YEL, 2); sfx("brk") end
  for i = #L.ber, 1, -1 do
    local b = L.ber[i]
    if abs(P.x + 3 - (b.x + 4)) < 7 and abs(P.y + 4 - (b.y + 4)) < 8 then
      SV.ber[S.w .. "-" .. S.f .. "-" .. b.k] = true
      S.berries = 1; S.gotBerry = true
      burst(b.x * Z + 8, b.y * Z + 8, 10, RED, 2); sfx("berry")
      table.remove(L.ber, i)
    end
  end
  local gl = L.goal
  if P.x + 6 > gl.x and P.x < gl.x + 8 and P.y + 8 > gl.y - 8 and P.y < gl.y + 8 then
    if bossMode then bossMode = false; st = "win"; stT = 0 else faseClear() end
    return false
  end
  return true
end

-- ---------- update ----------
local function update()
  stT = stT + 1
  tick = tick + 1
  if st ~= "cut" then  -- a cutscene escolhe a propria musica
    if st == "title" or st == "options" or st == "select" or st == "win" or st == "transition" then music("menu") else music(MUS.stage and "stage" or (bossMode and "boss" or ("w" .. S.w))) end
  end
  local np, h = Keys.newPress, Keys.held
  if ending and not fade then
    ending = false
    fadeTo(function() bossMode = false; startCut("final") end, "bars")
  end
  if st == "cut" and not fade then return cutUpdate(np) end
  if fade then  -- cortina: fecha, troca de tela, abre (jogo parado)
    fade.t = fade.t + 1
    if fade.t == 14 then fade.fn() end
    if fade.t >= 28 then fade = nil end
    return true
  end

  if st == "title" then
    if np.Up then menuSel = (menuSel - 2) % 3 + 1 end
    if np.Down then menuSel = menuSel % 3 + 1 end
    local choice
    if np.A or np.Start then choice = menuSel end
    if Stylus.newPress then for i, b in ipairs(BT_TITLE) do if inside(b) then choice = i end end end
    if choice == 1 then fadeTo(function() startCut("intro") end, "bars")
    elseif choice == 2 then fadeTo(function() st = "select" end)
    elseif choice == 3 then fadeTo(function() st, menuSel = "options", LANG end) end

  elseif st == "options" then
    if np.Up then menuSel = max(1, menuSel - 1) end
    if np.Down then menuSel = min(4, menuSel + 1) end
    local choice
    if np.A or np.Start then choice = menuSel end
    if np.B then choice = 4 end
    if Stylus.newPress then for i, b in ipairs(BT_OPT) do if inside(b) then choice = i end end end
    if choice == 4 then fadeTo(function() st, menuSel = "title", 3 end)
    elseif choice then setLang(choice); menuSel = choice end

  elseif st == "select" then
    if np.Left then sel.w = max(1, sel.w - 1) end
    if np.Right then sel.w = min(6, sel.w + 1) end
    if np.Up then sel.f = max(1, sel.f - 1) end
    if np.Down then sel.f = min(4, sel.f + 1) end
    local go = np.A or np.Start
    if np.B then fadeTo(function() st = "title" end) end
    if Stylus.newPress then
      for i = 1, 6 do if inside(worldBtn(i)) then sel.w = i end end
      for i = 1, 4 do if inside(faseBtn(i)) then if sel.f == i then go = true end; sel.f = i end end
      if inside(BT_GO) then go = true end
      if inside(BT_BACK) then fadeTo(function() st = "title" end) end
    end
    if go and unlockedIdx(sel.w, sel.f) then fadeTo(function() startFase(sel.w, sel.f) end) end

  elseif st == "play" then
    local tap = Stylus.newPress
    if np.Start or (tap and inside(BT_PLAY[1])) then st = "pause"; menuSel = 1; return true end
    if np.Select or (tap and inside(BT_PLAY[2])) then kill(); return true end
    local mx = (h.Right and 1 or 0) - (h.Left and 1 or 0)
    local my = (h.Down and 1 or 0) - (h.Up and 1 or 0)
    local jh = h.A or h.B
    -- se o FPS cair, roda 2 passos de fisica por quadro (velocidade constante)
    -- sem relogio: usa o FPS (2 passos se estiver abaixo de 45)
    local steps = (not readClock and NB_FPS and NB_FPS > 0 and NB_FPS < 45) and 2 or 1
    if readClock then
      local now = readClock()
      local dt = now - lastT
      lastT = now
      if dt > 0 and dt < 100 then
        physAcc = physAcc + dt * 0.06
        steps = max(1, min(2, floor(physAcc + 0.5)))
        physAcc = max(-0.5, min(0.5, physAcc - steps))
      end
    end
    local pj, pd = np.A or np.B, np.X or np.Y or np.R or np.L
    for i = 1, steps do
      if not playStep(mx, my, jh, i == 1 and pj, i == 1 and pd) then break end
    end
    -- tremida das plataformas que vao cair
    for _, o in ipairs(L.cr) do
      if o.s == 1 and o.obj then
        local nsh = (tick % 4 < 2) and 1 or -1
        if nsh ~= o.sh then o.sh = nsh; pcall(Canvas.setAttr, o.obj, ATTR_X1, o.x * TS + nsh) end
      elseif o.sh ~= 0 and o.s == 0 then
        o.sh = 0; if o.obj then pcall(Canvas.setAttr, o.obj, ATTR_X1, o.x * TS) end
      end
    end

  elseif st == "dead" then
    if stT > 30 then fadeTo(function() loadRoom(); st = "play" end) end

  elseif st == "pause" then
    if np.Up then menuSel = max(1, menuSel - 1) end
    if np.Down then menuSel = min(4, menuSel + 1) end
    local choice
    if np.A then choice = menuSel end
    if np.Start or np.B then choice = 1 end
    if Stylus.newPress then for i, b in ipairs(BT_PAUSE) do if inside(b) then choice = i end end end
    if choice == 1 then st = "play"
    elseif choice == 2 then st = "play"; kill()
    elseif choice == 3 then fadeTo(function() saveGame(); st = "select" end)
    elseif choice == 4 then setSound(not sndOn) end

  elseif st == "clear" then
    if stT > 30 and (np.A or np.Start or (Stylus.newPress and inside(BT_CLEAR))) then fadeTo(nextFase, "bars") end

  elseif st == "transition" then
    -- tela de transicao entre mundos (auto apos ~2.5s ou botao)
    if stT > 150 or (stT > 40 and (np.A or np.Start or Stylus.newPress)) then
      fadeTo(function() startFase(sel.w, sel.f) end)
    end

  elseif st == "win" then
    if stT > 60 and (np.A or np.Start or Stylus.newPress) then fadeTo(function() st = "title"; menuSel = 1 end, "bars") end
  end

  for i = #parts, 1, -1 do
    local q = parts[i]
    q.x = q.x + q.vx; q.y = q.y + q.vy; q.vx = q.vx * 0.9; q.vy = q.vy * 0.9; q.l = q.l - 1
    if q.l <= 0 then table.remove(parts, i) end
  end
  return true
end

-- ---------- desenho ----------
local function onScreen(sx, sy) return sx > -48 and sx < SW and sy > -32 and sy < SH end
local function spr(sx, sy, col, row) screen.blit(SCREEN_UP, sx, sy, TILES, col * TS, row * TS, TS, TS) end
local function S2(v) return floor(v * Z) end   -- posicao logica -> tela

local function drawScene()
  local tx, ty = camTarget()
  camX = camX + (tx - camX) * 0.18
  camY = camY + (ty - camY) * 0.22
  if ty - camY > 56 then camY = ty - 56 elseif camY - ty > 56 then camY = ty + 56 end
  local cx, cy = floor(camX + 0.5), floor(camY + 0.5)

  if shake > 0 then
    shake = shake - 1
    cy = max(0, min(MAXCY, cy + (shake % 4 < 2 and 2 or -2)))
  end
  drawBg(bossMode and BG_BOSS or getMenuBg(S.w), floor(cx * 0.1), floor(cy * 0.25))
  local x0, x1, blit, grid = cx - TS, cx + SW, screen.blit, L.grid
  for ty = floor(cy / TS), min(GH - 1, floor((cy + SH - 1) / TS)) do
    local r, sy = L.rows[ty], ty * TS - cy
    for i = 1, #r do
      local t = r[i]
      local px = t.px
      if px > x0 and px < x1 then
        local o = t.cr
        if o then
          if o.s < 2 then blit(SCREEN_UP, px - cx + (o.s == 1 and (tick % 4 < 2 and 1 or -1) or 0), sy, TILES, t.u, t.v, TS, TS) end
        elseif not t.b or grid[ty][t.x] == "b" then
          blit(SCREEN_UP, px - cx, sy, TILES, t.u, t.v, TS, TS)
        end
      end
    end
  end

  if bossMode then
    local fy = 38 * TS - cy
    if fy < 192 then rect(SCREEN_UP, 0, max(0, fy), 256, 192, DARK) end
  end
  ambient(bossMode and 7 or S.w, L.tick, cx, cy)
  drawFoes(cx, cy)

  for _, m in ipairs(L.mp) do
    local sx, sy = S2(m.x) - cx, S2(m.y) - cy
    if onScreen(sx, sy) then
      for i = 0, floor(m.w * Z / TS) - 1 do spr(sx + i * TS, sy, 0, 7) end
    end
  end
  for _, s in ipairs(L.spr) do
    local sx, sy = S2(s.x) - cx, S2(s.y) - cy
    if onScreen(sx, sy) then spr(sx, sy, s.a > 0 and 1 or 0, 6) end
  end
  for _, k in ipairs(L.cry) do
    local sx, sy = S2(k.x) - cx, S2(k.y) - cy + ((tick % 40 < 20) and 0 or 1)
    if onScreen(sx, sy) then spr(sx, sy, k.t == 0 and 2 or 3, 6) end
  end
  for _, b in ipairs(L.ber) do
    local sx, sy = S2(b.x) - cx, S2(b.y) - cy + ((tick % 30 < 15) and 0 or 1)
    if onScreen(sx, sy) then spr(sx, sy, SV.ber[S.w .. "-" .. S.f .. "-" .. b.k] and 5 or 4, 6) end
  end
  local gx, gy = S2(L.goal.x) - cx, S2(L.goal.y) - cy
  if onScreen(gx, gy) then spr(gx, gy, (tick % 24 < 12) and 6 or 7, 6) end

  if st ~= "dead" then
    local fr
    local run = P.onG and abs(P.vx) > 0.4
    if P.dt > 0 then fr = 7
    elseif P.sl then fr = 6
    elseif not P.onG then fr = P.vy < 0 and 4 or 5
    elseif run then fr = 2 + floor(tick / 4) % 2
    else fr = 0 + floor(tick / 28) % 2 end
    local face = P.sl and P.wall or P.dir
    -- rows 0-1 pronta, 2-3 usada, 4-5 AZUL (dash ativo) — tudo no mesmo fox.png
    local row
    if P.dt > 0 then
      row = 4 + (face < 0 and 1 or 0)
    else
      row = (P.dash == 1 and 0 or 2) + (face < 0 and 1 or 0)
    end
    local px = S2(P.x - 6) - cx
    local py = S2(P.y - 5) - cy
    -- rastro de dash bem mais forte e longo (estilo Sonic / Celeste)
    if P.dt > 0 then
      local dx, dy = P.dx or 0, P.dy or 0
      -- ghosts longos da raposa
      for k = 7, 1, -1 do
        local ax = px - floor(dx * k * 6)
        local ay = py - floor(dy * k * 5)
        if onScreen(ax, ay) then
          screen.blit(SCREEN_UP, ax, ay, FOX, fr * FS, row * FS, FS, FS)
        end
      end
      -- faixas de energia cyan atrás
      for k = 1, 5 do
        local ax = px - floor(dx * k * 7) + 8
        local ay = py - floor(dy * k * 6) + 10
        local s = 3 + (k % 2)
        if onScreen(ax, ay) then
          rect(SCREEN_UP, ax, ay, ax + s, ay + s, CYAN)
          rect(SCREEN_UP, ax + 2, ay - 2, ax + 2 + s, ay - 2 + s, WHITE)
        end
      end
    end
    screen.blit(SCREEN_UP, px, py, FOX, fr * FS, row * FS, FS, FS)
  end

  for _, q in ipairs(parts) do
    local px, py = floor(q.x) - cx, floor(q.y) - cy
    rect(SCREEN_UP, px, py, px + 2, py + 2, q.c)
  end
  if banT > 0 then
    local n = string.upper(FASE_NAMES[S.w][S.f])
    local alpha = banT > 120 and (150 - banT) or (banT < 30 and banT or 30)
    -- barra mais dramatica no inicio da fase
    rect(SCREEN_UP, 0, 0, 255, 28, DARK)
    rect(SCREEN_UP, 0, 28, 255, 30, accC or ON1)
    screen.print(SCREEN_UP, 128 - #n * 3, 8, n, WHITE)
    local sub = "MUNDO " .. S.w .. "  ·  FASE " .. S.f
    screen.print(SCREEN_UP, 128 - #sub * 3, 18, sub, accC or CYAN)
  end
  return cx, cy
end

local function drawHUD(cx, cy)
  local sc, pr = SCREEN_DOWN, screen.print
  rect(sc, 0, 0, 256, 192, DARK)
  pr(sc, 6, 4, "MUNDO " .. S.w .. "-" .. S.f, accC)
  pr(sc, 6, 30, FASE_NAMES[S.w][S.f], WHITE)
  pr(sc, 6, 50, "Tempo: " .. fmt(S.frames), CYAN)
  pr(sc, 6, 62, "Mortes: " .. S.deaths, GREY)
  pr(sc, 6, 74, "Morango: " .. S.berries .. "/1", RED)
  pr(sc, 6, 92, P.dash == 1 and "Dash: PRONTO" or "Dash: usado", P.dash == 1 and CYAN or BLUE)
  if L.wind ~= 0 then pr(sc, 6, 110, "Vento >>>", WHITE) end
  pr(sc, 6, 134, bgImg and "Fundo: PNG" or "Fundo: PNG nao carregou", GREY)
  pr(sc, 6, 148, "FPS: " .. tostring(NB_FPS or 0), GREY)
  for i = 1, #L.mini do local r = L.mini[i]; rect(sc, r[1], r[2], r[3], r[4], r[5]) end
  local px, py = 182 + floor(P.x / 4), 30 + floor(P.y / 4)
  rect(sc, px - 1, py - 1, px + 2, py + 2, ORANGE)
  local gx, gy = 182 + floor(L.goal.x / 4), 30 + floor(L.goal.y / 4)
  rect(sc, gx, gy - 2, gx + 2, gy + 2, YEL)
  for i = 1, 2 do
    local b = BT_PLAY[i]
    rect(sc, b[1], b[2], b[3], b[4], PANEL)
    pr(sc, b[1] + 14, b[2] + 6, i == 1 and "PAUSA" or "REINICIAR", WHITE)
  end
end

local function centered(scr, y, txt, c) txt = tr(txt); screen.print(scr, 128 - #txt * 3, y, txt, c or WHITE) end

local function sceneUp(wi, foxX)
  local w = WORLDS[wi]
  grad(SCREEN_UP, 0, 0, 255, 191, hex(w.sky[1]), hex(w.sky[2]))
  local bg = getMenuBg(wi)
  if bg then drawBg(bg, 0, 95) end
  for i = 0, 9 do  -- folhas/neve caindo
    local x = floor(i * 37 + tick * 0.4 * (i % 3 + 1)) % 256
    local y = floor(i * 53 + tick * (0.5 + (i % 3) * 0.25)) % 176
    rect(SCREEN_UP, x, y, x + 1, y + 1, hex(w.acc))
  end
  for x = 0, 21 do spr(x * TS, 168, 0, wi - 1); spr(x * TS, 180, 1, wi - 1) end
  spr(28, 156, 0, 6); spr(214, 150 + ((tick % 30 < 15) and 0 or 1), 4, 6)
  screen.blit(SCREEN_UP, foxX or 116, 148, FOX, (floor(tick / 28) % 2) * FS, 0, FS, FS)
end

local function drawLogo()
  sceneUp(1)
  local bob = (floor(tick / 24) % 2)
  if LOGO then screen.blit(SCREEN_UP, 0, 18 + bob, LOGO)
  else centered(SCREEN_UP, 34, "F E N N   C L I M B", YEL) end
  centered(SCREEN_UP, 80, "edicao Nintendo DS", WHITE)
  if tick % 60 < 40 and st == "title" then centered(SCREEN_UP, 108, "aperte A", ON1) end
end

local function drawSelect()
  local w = WORLDS[sel.w]
  local open = unlockedIdx(sel.w, 1)
  sceneUp(sel.w, 160)
  rect(SCREEN_UP, 18, 14, 240, 128, SHADOW)
  grad(SCREEN_UP, 16, 12, 238, 126, hex("221c48"), hex("120f26"))
  screen.drawRect(SCREEN_UP, 16, 12, 238, 126, hex("4a4290"))
  centered(SCREEN_UP, 20, "MUNDO " .. sel.w, hex(w.acc))
  centered(SCREEN_UP, 34, open and w.n or "???", WHITE)
  centered(SCREEN_UP, 46, open and w.sub or "complete o mundo anterior", GREY)
  rect(SCREEN_UP, 40, 58, 214, 59, SCARF)
  if open then for i, t in ipairs(w.tips) do screen.print(SCREEN_UP, 30, 66 + (i - 1) * 14, t, WHITE) end
  else padlock(SCREEN_UP, 123, 80) end

  bgDown("ESCOLHA A FASE")
  for i = 1, 6 do
    local b, wo = worldBtn(i), unlockedIdx(i, 1)
    local y0 = b[2] - (i == sel.w and 2 or 0)
    rect(SCREEN_DOWN, b[1] + 2, y0 + 3, b[3] + 2, b[4] + 3, SHADOW)
    if wo then grad(SCREEN_DOWN, b[1], y0, b[3], b[4], hex(WORLDS[i].sky[2]), hex(WORLDS[i].sky[1]))
    else rect(SCREEN_DOWN, b[1], y0, b[3], b[4], hex("1a1830")) end
    screen.drawRect(SCREEN_DOWN, b[1], y0, b[3], b[4], i == sel.w and ON1 or hex("4a4290"))
    if wo then screen.print(SCREEN_DOWN, b[1] + 15, y0 + 8, tostring(i), WHITE) else padlock(SCREEN_DOWN, b[1] + 14, y0 + 6) end
  end
  for i = 1, 4 do
    local b, fo = faseBtn(i), unlockedIdx(sel.w, i)
    drawBtn(b, "", i == sel.f, not fo)
    local y = b[2] - (i == sel.f and 1 or 0)
    rect(SCREEN_DOWN, b[1] + 3, y + 3, b[1] + 26, y + 18, fo and hex(w.acc) or hex("3a3858"))
    screen.print(SCREEN_DOWN, b[1] + 6, y + 7, sel.w .. "-" .. i, SHADOW)
    screen.print(SCREEN_DOWN, b[1] + 34, y + 7, fo and FASE_NAMES[sel.w][i] or "BLOQUEADA", i == sel.f and hex("2a1408") or (fo and WHITE or GREY))
    if fo then screen.blit(SCREEN_DOWN, b[3] - 18, y + 5, TILES, (hasBerry(sel.w, i) and 4 or 5) * TS, 6 * TS, TS, TS)
    else padlock(SCREEN_DOWN, b[3] - 16, y + 5) end
  end
  drawBtn(BT_GO, "JOGAR", unlockedIdx(sel.w, sel.f), not unlockedIdx(sel.w, sel.f))
  drawBtn(BT_BACK, "VOLTAR", false)
end

local function draw()
  if st == "title" then
    drawLogo()
    bgDown(tr("ESCALE A MONTANHA!"))
    for i, b in ipairs(BT_TITLE) do drawBtn(b, tr(b[5]), i == menuSel) end
    rect(SCREEN_DOWN, 26, 124, 232, 168, SHADOW)
    grad(SCREEN_DOWN, 24, 122, 230, 166, hex("221c48"), hex("120f26"))
    screen.drawRect(SCREEN_DOWN, 24, 122, 230, 166, hex("4a4290"))
    screen.print(SCREEN_DOWN, 36, 130, tr("Fases:    ") .. (SV.unlocked - 1) .. "/24", WHITE)
    screen.print(SCREEN_DOWN, 36, 142, tr("Morangos: ") .. countBerries() .. "/24", RED)
    screen.print(SCREEN_DOWN, 36, 154, tr("Mortes:   ") .. SV.deaths, GREY)
    screen.blit(SCREEN_DOWN, 198, 138, TILES, 4 * TS, 6 * TS, TS, TS)
    centered(SCREEN_DOWN, 178, "D-PAD + A ou toque", GREY)
  elseif st == "options" then
    drawLogo()
    bgDown(tr("OPCOES"))
    centered(SCREEN_DOWN, 32, "IDIOMA", GREY)
    for i, b in ipairs(BT_OPT) do drawBtn(b, tr(b[5]), i == menuSel) end
    local b = BT_OPT[LANG]  -- marca o idioma atual
    rect(SCREEN_DOWN, b[1] - 14, b[2] + 8, b[1] - 6, b[2] + 14, YEL)
  elseif st == "select" then
    drawSelect()
  elseif st == "play" or st == "dead" then
    drawHUD(drawScene())
  elseif st == "pause" then
    drawScene()
    rect(SCREEN_UP, 64, 80, 191, 110, DARK)
    centered(SCREEN_UP, 91, "PAUSA", YEL)
    bgDown(tr("PAUSA"))
    for i, b in ipairs(BT_PAUSE) do
      local label = b[5]
      if i == 4 then label = SND and ("SOM: " .. (sndOn and "LIGADO" or "DESLIGADO")) or ("SOM: " .. SND_MSG) end
      drawBtn(b, tr(label), i == menuSel)
    end
  elseif st == "clear" then
    drawScene()
    rect(SCREEN_UP, 32, 70, 223, 120, DARK)
    centered(SCREEN_UP, 82, "FASE CONCLUIDA!", accC)
    centered(SCREEN_UP, 100, FASE_NAMES[S.w][S.f], WHITE)
    bgDown(tr("FASE CONCLUIDA!"))
    centered(SCREEN_DOWN, 40, "Tempo:   " .. fmt(S.frames), CYAN)
    centered(SCREEN_DOWN, 50, "Mortes:  " .. S.deaths, GREY)
    centered(SCREEN_DOWN, 70, "Morango: " .. S.berries .. "/1", RED)
    drawBtn(BT_CLEAR, "CONTINUAR", true)
  elseif st == "transition" then
    -- tela de transicao de mundo (mais dramatica)
    local nw = WORLDS[sel.w]
    local sky1, sky2 = hex(nw.sky[1]), hex(nw.sky[2])
    local acc = hex(nw.acc)
    screen.drawGradientRect(SCREEN_UP, 0, 0, 255, 191, sky1, sky1, sky2, sky2)

    -- chuva de particulas / estrelas densas
    for i = 0, 48 do
      local speed = 0.6 + (i % 5) * 0.35
      local x = (i * 41 + floor(tick * speed)) % 256
      local y = (i * 29 + floor(tick * (0.4 + (i % 3) * 0.2))) % 192
      local sz = (i % 7 == 0) and 2 or 1
      local col = (i % 4 == 0) and acc or ((i % 3 == 0) and WHITE or GREY)
      rect(SCREEN_UP, x, y, x + sz, y + sz, col)
    end

    -- faixas diagonais de energia passando
    local band = floor(stT * 2.2) % 280 - 40
    for b = 0, 3 do
      local bx = band + b * 18
      if bx > -20 and bx < 276 then
        rect(SCREEN_UP, bx, 0, bx + 3, 192, acc)
        rect(SCREEN_UP, bx + 4, 0, bx + 5, 192, WHITE)
      end
    end

    drawBg(getMenuBg(sel.w), floor(stT / 6) % 32, 80 + floor(sin(stT * 0.05) * 8))

    -- card principal com entrada mais lenta e sombra
    local k = 1 - min(1, stT / 42)
    local dy = floor(k * k * 170)
    local pulse = floor(sin(stT * 0.12) * 2)

    rect(SCREEN_UP, 14, 42 + dy, 242, 158 + dy, SHADOW)
    rect(SCREEN_UP, 18, 46 + dy, 238, 154 + dy, DARK)
    screen.drawRect(SCREEN_UP, 18, 46 + dy, 238, 154 + dy, acc)
    screen.drawRect(SCREEN_UP, 20, 48 + dy, 236, 152 + dy, WHITE)

    -- numero do mundo grande
    centered(SCREEN_UP, 58 + dy + pulse, "MUNDO " .. sel.w, acc)
    -- nome
    centered(SCREEN_UP, 80 + dy, nw.n, WHITE)
    -- subtitulo
    centered(SCREEN_UP, 100 + dy, nw.sub, GREY)

    -- linha decorativa
    rect(SCREEN_UP, 60, 118 + dy, 196, 119 + dy, acc)

    if stT > 50 then
      local blink = (floor(stT / 18) % 2 == 0)
      if blink then
        centered(SCREEN_UP, 136 + dy, "A / START para continuar", ON1)
      else
        centered(SCREEN_UP, 136 + dy, "A / START para continuar", GREY)
      end
    end

    -- tela de baixo
    bgDown("NOVO MUNDO")
    rect(SCREEN_DOWN, 12, 28, 244, 148, SHADOW)
    grad(SCREEN_DOWN, 10, 26, 242, 146, hex("221c48"), hex("120f26"))
    screen.drawRect(SCREEN_DOWN, 10, 26, 242, 146, acc)

    for i, tip in ipairs(nw.tips) do
      local ty = 38 + (i - 1) * 22
      rect(SCREEN_DOWN, 20, ty + 4, 24, ty + 8, acc)
      screen.print(SCREEN_DOWN, 32, ty, tip, WHITE)
    end
    centered(SCREEN_DOWN, 160, "Prepare-se...", GREY)
  elseif st == "win" then
    drawLogo()
    rect(SCREEN_UP, 24, 100, 231, 120, DARK)
    centered(SCREEN_UP, 107, "VOCE CHEGOU AO TOPO!", YEL)
    bgDown("PARABENS!")
    centered(SCREEN_DOWN, 60, "Obrigado por jogar", WHITE)
    centered(SCREEN_DOWN, 80, "Mortes totais: " .. SV.deaths, GREY)
    centered(SCREEN_DOWN, 140, "Toque para voltar", GREY)
  end
end

local swipe, lastSt = 0, "title"
local function drawFade()
  -- persianas rapidas ao pausar e voltar
  if st ~= lastSt then
    if st == "pause" or lastSt == "pause" then swipe = 8 end
    lastSt = st
  end
  if swipe > 0 then
    for i = 0, 11 do rect(SCREEN_UP, 0, i * 16, 256, i * 16 + swipe, DARK) end
    swipe = swipe - 1
  end
  if not fade then return end
  if fade.kind == "iris" then  -- circulo que fecha e abre, em faixas de 8px
    local k = fade.t <= 14 and fade.t / 14 or (28 - fade.t) / 14
    local R, mx = (1 - k) * 290, fade.x
    for y = 0, 184, 8 do
      local d = y + 4 - fade.y
      local h = R * R > d * d and floor(sqrt(R * R - d * d)) or 0
      if h == 0 then rect(SCREEN_UP, 0, y, 256, y + 8, DARK)
      else
        local a, b = mx - h, mx + h
        if a > 0 then rect(SCREEN_UP, 0, y, a, y + 8, DARK); rect(SCREEN_UP, a, y, a + 2, y + 8, SCARF) end
        if b < 256 then rect(SCREEN_UP, b, y, 256, y + 8, DARK); rect(SCREEN_UP, b - 2, y, b, y + 8, SCARF) end
      end
    end
    return
  end
  local k = fade.t <= 14 and fade.t / 14 or (28 - fade.t) / 14
  for i = 0, 7 do
    local p = max(0, min(1, k * 1.5 - i * 0.07))
    local wd = floor(p * 256)
    if wd > 0 then
      local x0 = (i % 2 == 0) and 0 or 256 - wd
      rect(SCREEN_UP, x0, i * 24, x0 + wd, i * 24 + 24, DARK)
      if wd < 256 then
        local e = (i % 2 == 0) and wd - 3 or x0
        e = max(0, e)
        rect(SCREEN_UP, e, i * 24, e + 3, i * 24 + 24, SCARF)
      end
    end
  end
end

-- ---------- cutscenes ----------
local cut = { name = "intro", i = 1, t = 0 }
local TEXTS = { {
  intro = { { "Na floresta, a raposa guardava", "seus preciosos morangos." },
            { "Ate que um robo apareceu...", "e roubou todos eles!" },
            { "Depois, espalhou os morangos", "por varios mundos." },
            { "A raposa nao vai deixar barato.", "Hora de recuperar tudo!" } },
  final = { { "O robo nao aguentou.", "Seus circuitos vao explodir!" },
            { "Com os morangos de volta,", "a nave chega para o resgate." },
            { "La de cima, ela ve o vilao explodir", "e segue rumo a casa.  FIM" } },
},
{ intro = { { "In the forest, the fox kept", "her precious strawberries." },
            { "Until a robot showed up...", "and stole every single one!" },
            { "Then it scattered them", "across many worlds." },
            { "The fox won't let it slide.", "Time to get them all back!" } },
  final = { { "The robot couldn't take it.", "Its circuits are about to blow!" },
            { "With the strawberries back,", "a ship arrives to the rescue." },
            { "From up there she watches it blow", "and heads back home.  THE END" } } },
{ intro = { { "En el bosque, la zorra guardaba", "sus preciadas fresas." },
            { "Hasta que aparecio un robot...", "y se las robo todas!" },
            { "Luego las esparcio", "por varios mundos." },
            { "La zorra no lo va a permitir.", "Hora de recuperarlo todo!" } },
  final = { { "El robot no aguanto.", "Sus circuitos van a explotar!" },
            { "Con las fresas de vuelta,", "una nave llega al rescate." },
            { "Desde arriba lo ve explotar", "y vuelve a casa.  FIN" } } } }
startCut = function(name)
  cut.name, cut.i, cut.t, st = name, 1, 0, "cut"
  bossImg = bossImg or img("chefe.png")
  fxImg = fxImg or img("fx.png")
  cut.ship = cut.ship or img("nave.png")
  cut.planet = nil
end
-- memoria de video e curta: solta os desenhos grandes antes de uma imagem cheia
local winImg
local function drop(i) if i then pcall(Image.destroy, i) end end
local function freeVram()
  drop(bgImg); drop(foeImg); drop(bossImg); drop(fxImg); drop(rayImg)
  drop(cut.ship); drop(cut.planet)
  bgImg, bgImgW, foeImg, bossImg, fxImg, rayImg, cut.ship, cut.planet = nil, nil, nil, nil, nil, nil, nil, nil
end
-- carrega so quando precisa e solta ao sair da tela
local function screens()
  if st ~= "cut" and cut.fim ~= nil then drop(cut.fim); cut.fim = nil end
  if st ~= "win" and winImg ~= nil then drop(winImg); winImg = nil end
  if st == "cut" and cut.name == "final" and cut.i == 3 and cut.fim == nil then
    freeVram(); cut.fim = img("final.png")
    if cut.fim then fxImg = img("fx.png") end
  elseif st == "win" and winImg == nil then
    drop(cut.fim); cut.fim = nil; freeVram(); winImg = img("vitoria.png")
  end
end
local FIRE = { hex("ff8a2a"), hex("ffd23f"), hex("fff0a0") }
local function drawWin()
  local t, fill = stT, screen.drawFillRect
  screen.blit(SCREEN_UP, 0, 0, winImg, 0, 0, 256, 192)
  for i = 1, 7 do  -- chama e fagulhas
    local k = (t * (1 + i % 3) / 2 + i * 13) % 40
    local x = floor(100 + sin((t + i * 9) * 0.11) * (3 + k / 6) + (i % 3 - 1) * 4)
    local y = floor(160 - k * 1.6)
    local z = k < 14 and 2 or 1
    fill(SCREEN_UP, x, y, x + z, y + z, FIRE[i % 3 + 1])
  end
  for i = 1, 8 do  -- estrelas piscando
    if (floor(t / 14) + i) % 4 == 0 then
      local x, y = (i * 61) % 240 + 8, (i * 29) % 70 + 6
      fill(SCREEN_UP, x - 2, y, x + 3, y + 1, WHITE); fill(SCREEN_UP, x, y - 2, x + 1, y + 3, WHITE)
    end
  end
  local m = t % 240  -- estrela cadente
  if m < 30 then for k = 0, 5 do fill(SCREEN_UP, 40 + m * 4 - k * 4, 20 + m - k, 43 + m * 4 - k * 4, 21 + m - k, k < 2 and WHITE or GREY) end end
  for k = 0, 2 do  -- zzz
    local q = (t / 2 + k * 20) % 60
    screen.print(SCREEN_UP, floor(146 + q / 3 + sin(q / 8) * 3), floor(140 - q * 0.7), "z", WHITE)
  end
  if t > 40 then centered(SCREEN_UP, 41, "FIM", BLACK); centered(SCREEN_UP, 40, "FIM", YEL) end
  rect(SCREEN_DOWN, 0, 0, 256, 192, DARK)
  screen.drawRect(SCREEN_DOWN, 14, 14, 242, 178, PANEL2)
  centered(SCREEN_DOWN, 28, "JORNADA COMPLETA", YEL)
  centered(SCREEN_DOWN, 52, "Enfim, um bom descanso.", WHITE)
  local b = countBerries()
  screen.print(SCREEN_DOWN, 76, 90, tr("Morangos: ") .. b .. "/24", RED)
  screen.print(SCREEN_DOWN, 76, 108, tr("Mortes:   ") .. SV.deaths, GREY)
  for i = 0, 23 do rect(SCREEN_DOWN, 56 + (i % 12) * 12, 130 + floor(i / 12) * 10, 62 + (i % 12) * 12, 136 + floor(i / 12) * 10, i < b and RED or PANEL) end
  if floor(t / 30) % 2 == 0 then centered(SCREEN_DOWN, 160, "Toque para voltar", GREY) end
end

local function leave()
  if cut.name == "intro" then  -- JOGAR = jogo novo; para continuar, use FASES
    sel.w, sel.f = 1, 1
    startFase(1, 1)
  else st, stT = "win", 0 end
end
cutUpdate = function(np)
  cut.t = cut.t + 1
  local m = cut.name == "intro" and "ci" or "cf"
  music(MUS[m] and m or "menu")
  if np.Start then fadeTo(leave)
  elseif np.A or Stylus.newPress or cut.t > ((cut.name == "final" and cut.i == 3) and 900 or 360) then
    if cut.i < #TEXTS[LANG][cut.name] then fadeTo(function() cut.i, cut.t = cut.i + 1, 0 end, "bars")
    else fadeTo(leave, "bars") end
  end
  return true
end
local function fox(x, y, fr, left) clip(FOX, x, y, fr * 24, left and 24 or 0, 24, 24) end
local function robot(x, y, fr, left) if bossImg then clip(bossImg, x, y, fr * 32, left and 32 or 0, 32, 32) end end
local function berry(x, y) clip(TILES, floor(x), floor(y), 48, 72, 12, 12) end
local function bum(x, y, t) if fxImg then clip(fxImg, floor(x), floor(y), floor(t / 4) % 4 * 16, 0, 16, 16) end end
cutDraw = function()
  local n, i, t = cut.name, cut.i, cut.t
  local run = 2 + floor(t / 6) % 2
  local wbg = n == "intro" and ({ 1, 1, 4, 1 })[i] or ({ 7, 1, 4 })[i]
  if n == "final" and i == 3 and cut.fim then  -- ultima cena: ilustracao + explosoes
    screen.blit(SCREEN_UP, 0, 0, cut.fim, 0, 0, 256, 192)
    for k = 0, 3 do
      local q = t + k * 7
      bum(140 + (k * 29 + floor(q / 16) * 17) % 84, 26 + (k * 19 + floor(q / 16) * 11) % 60, q)
    end
  else
  drawBg({ wi = wbg }, i == 3 and n == "final" and t or 0, 40)
  if not (n == "final" and i == 3) and not (n == "intro" and i == 3) then
    rect(SCREEN_UP, 0, 160, 256, 162, WHITE); rect(SCREEN_UP, 0, 162, 256, 192, DARK)
  end
  if n == "intro" then
    if i == 1 then
      fox(70, 140, floor(t / 30) % 2)
      for k = 0, 4 do berry(110 + k * 18, 148) end
    elseif i == 2 then
      local rx = max(130, 270 - t * 3)
      fox(60, 140, 0)
      robot(t < 150 and rx or 130 + (t - 150) * 3, 129, t < 47 and 1 + floor(t / 6) % 2 or (t < 150 and 0 or 1), t < 150)
      for k = 0, 4 do  -- os morangos voam ate o robo
        local q = max(0, min(1, (t - 60 - k * 12) / 30))
        if q < 1 then berry(110 + k * 18 + (140 - 110 - k * 18) * q, 148 - sin(q * 3.14) * 40) end
      end
    elseif i == 3 then
      robot(112, 80, 3)
      for k = 0, 7 do
        local r, a = (t % 120) * 1.6, k * 0.785
        berry(122 + math.cos(a) * r, 90 + sin(a) * r)
      end
    else
      fox(-24 + t * 2, 140, run)
    end
    ambient(i == 3 and 4 or 1, t, 0, 0)
  else
    if i == 1 then
      local sh = t % 4 < 2 and 2 or -2
      if t < 150 then
        robot(112 + sh, 129, 7)
        for k = 0, 3 do bum(105 + (k * 29 + t) % 40, 120 + (k * 17 + t * 2) % 36, t + k * 3) end
      elseif t < 165 then rect(SCREEN_UP, 0, 0, 256, 192, WHITE)
      else for k = 0, 7 do
        local r = (t - 165) * 2
        bum(120 + math.cos(k * 0.785) * r, 140 + sin(k * 0.785) * r, t)
      end end
      fox(40, 140, 0)
    elseif i == 2 then
      local sx, sy = min(100, -64 + t * 2), min(130, 20 + t)
      if cut.ship then clip(cut.ship, sx, sy, 0, floor(t / 4) % 2 * 32, 64, 32) end
      if t < 170 then fox(max(130, 220 - t), 140, t < 90 and run or 0, true) end
      for k = 0, 2 do if t < 170 then berry(max(150, 244 - t) + k * 14, 148) end end
    else
      local drop = min(70, floor(t / 3))
      if cut.planet then clip(cut.planet, 20, 100 + drop, 0, 0, 64, 64) end
      if cut.ship then clip(cut.ship, 30 + floor(t * 0.8), 100 - floor(t * 0.3), 0, floor(t / 4) % 2 * 32, 64, 32) end
    end
  end
  end
  rect(SCREEN_DOWN, 0, 0, 256, 192, DARK)
  local lines = TEXTS[LANG][n][i]
  for k = 1, 2 do screen.print(SCREEN_DOWN, 128 - #lines[k] * 3, 60 + k * 16, lines[k]:sub(1, max(0, floor(t / 2) - (k - 1) * #lines[1])), WHITE) end
  screen.print(SCREEN_DOWN, 50, 170, LANG == 2 and "A: next   START: skip" or (LANG == 3 and "A: seguir   START: saltar" or "A: avancar   START: pular"), GREY)
end

-- ---------- loop principal ----------
loadGame()
while true do
  Controls.read()
  if not update() then break end
  screens()
  if st == "cut" then cutDraw() elseif st == "win" and winImg then drawWin() else draw() end
  drawFade()
  render()
end
saveGame()
freeCanvases()
if SND then pcall(Sound.stopAllSFX); pcall(Sound.unloadBank) end
end -- MAIN

-- ---------- tela de erro legivel (em vez da tela azul) ----------
local ok, err = pcall(MAIN)
if not ok then
  local msg = tostring(err)
  pcall(function() local f = io.open("erro.txt", "w"); f:write(msg); f:close() end)
  local lines = {}
  for i = 1, #msg, 40 do lines[#lines + 1] = msg:sub(i, i + 39) end
  local red, white = Color.new(31, 8, 8), Color.new(31, 31, 31)
  while true do
    Controls.read()
    screen.print(SCREEN_UP, 8, 8, "O JOGO ENCONTROU UM ERRO", red)
    screen.print(SCREEN_UP, 8, 24, "Tire uma foto desta tela", white)
    screen.print(SCREEN_UP, 8, 36, "(tambem salvo em erro.txt)", white)
    screen.print(SCREEN_UP, 8, 170, "START: sair", white)
    for i, l in ipairs(lines) do screen.print(SCREEN_DOWN, 4, 4 + (i - 1) * 10, l, white) end
    render()
    if Keys.newPress.Start then break end
  end
end
