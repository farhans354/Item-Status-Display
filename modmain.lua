--[[
Item Status Display
Copyright (c) 2026 farhans354. All rights reserved.

Source code is shared for reference and personal use only.
Re-uploading, mirroring, or redistributing this mod (including
to Steam Workshop or any other platform), publishing modified
versions, or claiming it as your own work is NOT allowed
without written permission. See the LICENSE file for details.]]

-- ===== Persen persis dari server (opsional) ====================================================================
-- Mode bawaan client-only: tidak ada yang dibuat, jadi aman di server mana pun. Mode sinkron server (flag modinfo
-- client_only_mod = false): server mengirim persen aslinya (float) lewat variabel jaringan tambahan di entity
-- inventoryitem_classified, dibuat di server DAN client dengan urutan sama, sehingga durability points bisa persis.
do
    local dedicated = GLOBAL.TheNet ~= nil and GLOBAL.TheNet:IsDedicated()
    local info = GLOBAL.KnownModIndex ~= nil and GLOBAL.KnownModIndex:GetModInfo(modname) or nil
    -- proses server hanya memuat mod ini kalau mod server, jadi dedicated otomatis berarti mode sinkron
    local sync = dedicated or (info ~= nil and info.client_only_mod == false)

    if sync then
        AddPrefabPostInit("inventoryitem_classified", function(inst)
            inst.cp_exact = GLOBAL.net_float(inst.GUID, "inventoryitem.cp_exact", "cpexactdirty")
            if GLOBAL.TheWorld ~= nil and GLOBAL.TheWorld.ismastersim then
                inst.cp_exact:set(-1)
                local _Serialize = inst.SerializePercentUsed
                if _Serialize ~= nil then
                    inst.SerializePercentUsed = function(self, percent)
                        _Serialize(self, percent)
                        self.cp_exact:set((type(percent) == "number") and percent or -1)
                    end
                end
            end
        end)
        -- Shadow Prison (mantra Waxwell): server mengirim target dan sisa waktu tiap pilar supaya hitung mundur di client
        -- persis (ikut berkurang saat mob dipukul). Dibuat di server DAN client dengan urutan sama.
        AddPrefabPostInit("shadow_pillar", function(inst)
            inst.cp_tgt = GLOBAL.net_entity(inst.GUID, "shadow_pillar.cp_tgt", "cptgtdirty")
            inst.cp_left = GLOBAL.net_ushortint(inst.GUID, "shadow_pillar.cp_left", "cpleftdirty")
            if GLOBAL.TheWorld ~= nil and GLOBAL.TheWorld.ismastersim then
                local lastv, lastt = nil, 0
                inst:DoPeriodicTask(0.25, function(i)
                    local et = i.components.entitytracker
                    local tgt = et ~= nil and et:GetEntity("target") or nil
                    if tgt ~= nil and i.cp_tgt:value() ~= tgt then
                        i.cp_tgt:set(tgt)
                    end
                    local tm = i.components.timer
                    local l = tm ~= nil and tm:GetTimeLeft("lifetime") or nil
                    local now = GLOBAL.GetTime()
                    if l == nil then
                        if lastv ~= nil then
                            lastv = nil
                            i.cp_left:set(0)
                        end
                    elseif lastv == nil or math.abs(l - (lastv - (now - lastt))) > 0.25 then
                        lastv, lastt = l, now
                        i.cp_left:set(math.max(1, math.floor(l * 10 + 0.5)))
                    end
                end, 0)
            end
        end)
    end

    -- Proses server (dedicated) tidak butuh kode UI di bawah, berhenti di sini.
    if dedicated then
        local okl, lm = pcall(GetModConfigData, "DebugLog")
        if okl and type(lm) == "number" and lm >= 1 then
            print("[Item Status Display] server: pengirim persen persis aktif")
        end
        return
    end
end
local GMCD = GetModConfigData

-- Skala teks persen: level 1-8 -> 1 = 60%, 2 = 70%, ... 5 = 100% (default game) ... 8 = 130%.
-- Rumus: level * 0.1 + 0.5. Nilai lama dari versi sebelumnya (angka persen, mis. 80 atau 100)
-- tetap dikenali supaya setting lama tidak rusak.
local textscale = GMCD("TextScale")
if type(textscale) ~= "number" then
    textscale = 1
elseif textscale > 8 then
    textscale = textscale / 100 -- nilai lama berupa persen
else
    textscale = math.floor(textscale) * 0.1 + 0.5
end
if textscale > 1.3 then textscale = 1.3 end
if textscale < 0.6 then textscale = 0.6 end

-- Mode durability: 1 = persen (teks), 2 = bar, 4 = points (angka durability riil).
-- Nilai 3 dari versi lama (mode RGB) dianggap bar dengan presisi halus.
local displaymode = GMCD("DisplayMode")
local precision = nil
if displaymode == 3 then
    displaymode = 2
    precision = 0
end
if displaymode ~= 1 and displaymode ~= 2 and displaymode ~= 4 then
    displaymode = 2
end

-- Mode Points: posisi angka (1 = bawah, 2 = atas) dan ukuran (level 1-8 -> 40% - 110%, level 5 = 80%).
-- Rumus: 0.3 + level * 0.1. Dibuat lebih kecil dari teks persen supaya gambar item tetap terlihat.
local pointsposition = GMCD("PointsPosition")
if pointsposition ~= 1 and pointsposition ~= 2 then
    pointsposition = 1
end
local pointsscale = GMCD("PointsScale")
if type(pointsscale) ~= "number" then
    pointsscale = 5
end
pointsscale = math.floor(pointsscale)
if pointsscale < 1 then pointsscale = 1 end
if pointsscale > 8 then pointsscale = 8 end
pointsscale = 0.3 + pointsscale * 0.1
-- Widget info di atas slot equip (satu tabel supaya tidak memakan jatah variabel lokal file).
--   show    : 0 = mati, 1 = tangan + badan + kepala, 2 = tangan saja, 3 = badan + kepala saja (default 1)
--   colour  : 1 = ikut warna durability, 2 = putih (default 2)
--   light   : mode Bar, sumber cahaya/item berbasis waktu: 1 = waktu, 2 = persen (default 1)
--   gear    : mode Bar, item tangan/badan/kepala: 1 = persen, 2 = points (default 1)
--   size    : 1 = kecil, 2 = sedang, 3 = besar (default 2)
--   opacity : keburaman plat: 1 = 60%, 2 = 80%, 3 = 100% (default 3)
--   theme   : warna plat tab (tint di atas plat abu-abu): 1 = Grey, 2 = Teal (biru petrol), 3 = Brown (perunggu), 4 = Purple (ungu keabuan) (default 2 = Teal)
local WDC = {
    show = GMCD("WidgetShow"),
    colour = GMCD("WidgetColour"),
    light = GMCD("WidgetLightBar"),
    gear = GMCD("WidgetGearBar"),
    size = GMCD("WidgetSize"),
    opacity = GMCD("WidgetOpacity"),
    theme = GMCD("WidgetTheme"),
    dividers = GMCD("BarDividers"),
    barstyle = GMCD("BarStyle"),
    showapprox = false,    -- true = tampilkan "~" pada armor besar kalau angkanya perkiraan, false = sembunyikan

}
if WDC.show ~= 0 and WDC.show ~= 1 and WDC.show ~= 2 and WDC.show ~= 3 then WDC.show = 1 end
if WDC.colour ~= 1 then WDC.colour = 2 end
if WDC.light ~= 2 then WDC.light = 1 end
if WDC.gear ~= 2 then WDC.gear = 1 end
if WDC.size ~= 1 and WDC.size ~= 3 then WDC.size = 2 end
if WDC.opacity ~= 1 and WDC.opacity ~= 3 then WDC.opacity = 2 end
if WDC.theme ~= 2 and WDC.theme ~= 3 and WDC.theme ~= 4 then WDC.theme = 1 end
if WDC.dividers ~= 0 then WDC.dividers = 1 end
if WDC.barstyle ~= 1 and WDC.barstyle ~= 3 then WDC.barstyle = 2 end
-- Tampilan di durability 100% (item belum terpakai): 1 = sembunyikan (default), 0 = tampilkan.
-- Disimpan di tabel WDC supaya tidak memakan jatah variabel lokal file.
WDC.hidefull = GMCD("HideFull")
if WDC.hidefull ~= 0 then WDC.hidefull = 1 end
-- Format teks waktu: 1 = Simple (ringkas, TANPA "+"), 2 = Detailed (durasi penuh). PointsTimeFormat = mode Points, SpoilTimeFormat = makanan. Simple (makanan dan Points): menit ditulis "m" (7m).
WDC.timefmt = GMCD("PointsTimeFormat")
if WDC.timefmt ~= 2 then WDC.timefmt = 1 end
WDC.spoilfmt = GMCD("SpoilTimeFormat")
if WDC.spoilfmt ~= 2 then WDC.spoilfmt = 1 end
-- (TIDAK AKTIF) Tanda "+" kecil di teks waktu mode Points: PLUS_SIZE = ukuran relatif terhadap angka, PLUS_GAP = jarak ke angka. Saat ini FormatTime tidak menghasilkan "+", jadi dua nilai ini tidak berpengaruh. Dibiarkan kalau "+" mau dipakai lagi.
WDC.PLUS_SIZE = 0.85
WDC.PLUS_GAP = -4.5
-- Presisi bar: selalu halus (smooth). Opsi "Bar Precision" sudah dihapus dari menu.
precision = 0

-- Posisi bar: 1 = bawah, 2 = samping kanan, 3 = samping kiri, 4 = atas.
local position = GMCD("BarPosition")
if position ~= 1 and position ~= 2 and position ~= 3 and position ~= 4 then
    position = 1
end

-- Ketebalan bar: 1 = tipis, 2 = default, 3 = tebal.
local thickness = GMCD("BarThickness")
if thickness ~= 1 and thickness ~= 2 and thickness ~= 3 then
    thickness = 2
end

-- Mode warna: 1 = default (hijau ke merah ala Minecraft), 2 = custom (tiga warna pilihan sendiri).
-- Berlaku untuk mode Percent maupun Bar.
local colourmode = GMCD("ColourMode")
if colourmode ~= 1 and colourmode ~= 2 then
    colourmode = 1
end

-- Warna custom: 1-16 = nomor warna di COLOUR_PRESETS, khusus warna tengah 0 = Auto.
local function ColourId(name, default, allowauto)
    local v = GMCD(name)
    if type(v) ~= "number" then
        return default
    end
    v = math.floor(v)
    if v < (allowauto and 0 or 1) or v > 16 then
        return default
    end
    return v
end
local highid = ColourId("HighColour", 7, false)
local midid = ColourId("MidColour", 0, true)
local lowid = ColourId("LowColour", 1, false)

-- Kecerahan warna durability (persen 30-100, 100 = warna asli paling cerah). Berlaku untuk Percent,
-- Points dan Bar. Menu menawarkan 30-100; kode menerima 10-100, di luar itu (atau belum ada di config lama) dianggap 100.
local brightness = GMCD("ColourBrightness")
if type(brightness) ~= "number" then
    brightness = 100
end
brightness = math.floor(brightness)
if brightness < 10 or brightness > 100 then
    brightness = 100
end
brightness = brightness / 100
-- Aset gambar bar. HARUS didefinisikan sebelum setfenv di bawah, supaya terbaca oleh mod.
Assets = {
    Asset("ATLAS", "images/cp_bar.xml"),
    Asset("IMAGE", "images/cp_bar.tex"),
    -- cp_tab: plat tab widget equip (plat angka bawaan game, versi abu-abu netral, 9 bagian, diwarnai lewat tint tema)
    Asset("ATLAS", "images/cp_tab.xml"),
    Asset("IMAGE", "images/cp_tab.tex"),
    Asset("ATLAS", "images/cp_pill.xml"),
    Asset("IMAGE", "images/cp_pill.tex"),
    Asset("ATLAS", "images/cp_icon.xml"),
    Asset("IMAGE", "images/cp_icon.tex"),
    Asset("ANIM", "anim/sanity_arrow.zip"),
}
if WDC.barstyle == 2 then
    table.insert(Assets, Asset("ATLAS", "images/cp_sq.xml"))
    table.insert(Assets, Asset("IMAGE", "images/cp_sq.tex"))
end

WDC.postconstruct = AddClassPostConstruct -- dipakai modul suhu (thermal stone); harus diambil sebelum setfenv
WDC.prefabpostinit = AddPrefabPostInit -- dipakai modul cooldown (hitung mundur portal); harus diambil sebelum setfenv
WDC.simpostinit = AddSimPostInit -- dipakai cek nama prefab di akhir file; harus diambil sebelum setfenv (nil bila API tak ada, kode akhir sudah menjaga)
WDC.modname = modname   -- nama folder mod; harus diambil sebelum setfenv karena modname hanya ada di lingkungan mod
WDC.playerpostinit = AddPlayerPostInit -- dipakai modul cek ulang spoilage; harus diambil sebelum setfenv
WDC.assets = Assets -- dipakai preload atlas otomatis (Assets hanya terbaca sebelum setfenv)

-- Level log dari pengaturan modinfo "Debug Log": 0 = hanya error (default), 1 = umum, 2 = umum + thermal stone, 3 = umum + pengering.
WDC.logmode = GMCD("DebugLog")
if type(WDC.logmode) ~= "number" then
    WDC.logmode = 0
end

GLOBAL.setfenv(1, GLOBAL)
-- Log umum: hanya tercetak bila "Debug Log" bukan Off. Log error memakai print langsung, jadi selalu tercetak.
WDC.ilog = function(...)
    if WDC.logmode >= 1 then
        print(...)
    end
end
-- Pemuatan atlas gambar mod di build Android ini. Framework APK memuat atlas mod lewat daftar
-- preload_assets_auto.lua (file di folder mod). Bila atlas belum termuat saat HUD dibuat, gambar bar, widget equip,
-- warna kebusukan, dan kelembapan desiccant tampil kosong (log: "Invalid resource handle for atlas cp_bar.xml").
-- Di sini atlas dimuat lagi secara eksplisit, cara yang sama dipakai mod Too Many Items, dan cache preload
-- framework untuk mod ini dibersihkan dulu supaya pemuatan benar-benar dijalankan. Di game tanpa framework ini
-- bagian ini tidak melakukan apa-apa.
do
    local okp, errp = pcall(function()
        local preload = rawget(_G, "FW_PreloadAssets")
        if type(preload) ~= "function" then
            return
        end
        local name = WDC.modname
        if type(name) ~= "string" or name == "" then
            return
        end
        local per_mod = rawget(_G, "FW_PRELOAD_ASSET_CACHE")
        if type(per_mod) == "table" then
            per_mod[name] = nil
        end
        local batches = rawget(_G, "FW_PRELOAD_CACHE")
        if type(batches) == "table" then
            local prefix = name .. "|"
            for key in pairs(batches) do
                if type(key) == "string" and key:sub(1, #prefix) == prefix then
                    batches[key] = nil
                end
            end
        end
        local atlases, seen = {}, {}
        local assets = WDC.assets
        if type(assets) == "table" then
            for _, a in ipairs(assets) do
                if type(a) == "table" and a.type == "ATLAS" and type(a.file) == "string" and not seen[a.file] then
                    seen[a.file] = true
                    atlases[#atlases + 1] = a.file
                end
            end
        end
        if #atlases == 0 then
            WDC.ilog("[Item Status Display] preload atlas: tidak ada atlas di Assets, dilewati")
            return
        end
        local ok, res = pcall(preload, name, atlases)
        WDC.ilog("[Item Status Display] preload atlas: " .. tostring(ok) .. " " .. tostring(res) .. " (" .. #atlases .. " atlas)")
    end)
    if not okp then
        print("[Item Status Display] preload atlas error: " .. tostring(errp))
    end
end

-- Log diagnostik (sekali per sesi) untuk membantu melacak masalah di client_log.txt.
WDC.ilog("[Item Status Display] v1.0.1 dimuat: mode=" .. displaymode .. " presisi=" .. precision .. " posisi=" .. position .. " warna=" .. colourmode)

--Thanks hornet!
local ItemTile = require('widgets/itemtile')
local Image = require('widgets/image')
local _SetPercent = ItemTile.SetPercent

------------------------------------------------------------------
-- Warna
--
-- Semua warna dihitung dari satu fungsi ColourAt(t), t = 0 (hampir rusak) sampai 1 (utuh),
-- dipakai bersama oleh teks persen dan bar, jadi tampilannya selalu sama.
--   * Default : palet dari piksel PNG durability buatanmu (merah -> oranye -> kuning -> hijau).
--   * Custom  : tiga titik warna: Low di 0%, Mid di 50%, High di 100%. Di antara dua titik
--               warna dicampur linear, lalu kecerahannya disetel mengikuti kecerahan kedua titik
--               (bukan dipaksa putih), jadi campuran tidak pernah gelap tapi warna abu/putih
--               tetap abu/putih.
------------------------------------------------------------------
local SOFTEN = 0.10                 -- 0 = warna asli, makin besar makin hangat/lembut (0 - 0.3)
local TAN = { 0.90, 0.78, 0.55 }    -- warna perkamen slot, dipakai untuk melembutkan

-- Urutan HARUS sama dengan COLOUR_NAMES di modinfo.lua.
local COLOUR_PRESETS = {
    { 255, 20, 0 },     -- 1  Red
    { 255, 65, 0 },     -- 2  Vermilion
    { 255, 120, 0 },    -- 3  Orange
    { 255, 175, 0 },    -- 4  Amber
    { 255, 225, 0 },    -- 5  Yellow
    { 180, 255, 0 },    -- 6  Lime
    { 19, 255, 0 },     -- 7  Green
    { 0, 255, 130 },    -- 8  Mint
    { 0, 230, 255 },    -- 9  Cyan
    { 0, 160, 255 },    -- 10 SkyBlue
    { 30, 80, 255 },    -- 11 Blue
    { 130, 50, 255 },   -- 12 Purple
    { 220, 40, 255 },   -- 13 Magenta
    { 255, 80, 190 },   -- 14 Pink
    { 255, 255, 255 },  -- 15 White
    { 190, 195, 200 },  -- 16 Silver
}

-- Palet default. Format: { posisi 0-1, R, G, B }. Posisi = pusat rentang persen tiap tingkat di tabelmu.
-- Warna di antara dua titik dicampur linear; karena semua titik terang, hasilnya tetap terang.
local PALETTE = {
    { 0.00, 255, 19, 0 },
    { 0.12, 255, 19, 0 },
    { 0.19, 255, 68, 0 },
    { 0.26, 255, 101, 0 },
    { 0.33, 255, 150, 0 },
    { 0.40, 255, 183, 0 },
    { 0.47, 255, 215, 0 },
    { 0.54, 228, 255, 0 },
    { 0.61, 179, 255, 0 },
    { 0.68, 147, 255, 0 },
    { 0.75, 101, 255, 0 },
    { 0.82, 78, 255, 0 },
    { 0.89, 39, 255, 0 },
    { 0.96, 19, 255, 0 },
    { 1.00, 19, 255, 0 },
}

local function DefaultColour(t)
    local r, g, b
    if t <= PALETTE[1][1] then
        r, g, b = PALETTE[1][2], PALETTE[1][3], PALETTE[1][4]
    else
        local last = PALETTE[#PALETTE]
        r, g, b = last[2], last[3], last[4]
        for i = 2, #PALETTE do
            local hi = PALETTE[i]
            if t <= hi[1] then
                local lo = PALETTE[i - 1]
                local f = (t - lo[1]) / (hi[1] - lo[1])
                r = lo[2] + (hi[2] - lo[2]) * f
                g = lo[3] + (hi[3] - lo[3]) * f
                b = lo[4] + (hi[4] - lo[4]) * f
                break
            end
        end
    end
    return r / 255, g / 255, b / 255
end

-- RGB (0-1) <-> HSV (h dalam derajat 0-360, s dan v 0-1). Dipakai untuk warna tengah "Auto".
local function RGBtoHSV(r, g, b)
    local mx = math.max(r, g, b)
    local mn = math.min(r, g, b)
    local d = mx - mn
    local h = 0
    if d > 0 then
        if mx == r then
            h = ((g - b) / d) % 6
        elseif mx == g then
            h = (b - r) / d + 2
        else
            h = (r - g) / d + 4
        end
        h = h * 60
    end
    local s = 0
    if mx > 0 then
        s = d / mx
    end
    return h, s, mx
end

local function HSVtoRGB(h, s, v)
    h = h % 360
    local c = v * s
    local x = c * (1 - math.abs((h / 60) % 2 - 1))
    local m = v - c
    local r, g, b
    if h < 60 then
        r, g, b = c, x, 0
    elseif h < 120 then
        r, g, b = x, c, 0
    elseif h < 180 then
        r, g, b = 0, x, c
    elseif h < 240 then
        r, g, b = 0, c, x
    elseif h < 300 then
        r, g, b = x, 0, c
    else
        r, g, b = c, 0, x
    end
    return r + m, g + m, b + m
end

local LOW = COLOUR_PRESETS[lowid] or COLOUR_PRESETS[1]
local HIGH = COLOUR_PRESETS[highid] or COLOUR_PRESETS[7]

-- Warna tengah. Auto:
--   * kedua ujung berwarna jenuh -> ambil hue tengah lewat busur hue terpendek (hijau + merah = kuning,
--     bukan zaitun gelap; tepat berlawanan = lewat hue yang naik dari Low ke High)
--   * salah satu ujung putih/abu -> rata-rata RGB (hasil pastel, itu wajar); untuk jalur khusus,
--     pilih warna tengah sendiri, misalnya putih - kuning - merah.
local MID
if midid >= 1 and COLOUR_PRESETS[midid] ~= nil then
    MID = COLOUR_PRESETS[midid]
else
    local lh, ls, lv = RGBtoHSV(LOW[1] / 255, LOW[2] / 255, LOW[3] / 255)
    local hh, hs, hv = RGBtoHSV(HIGH[1] / 255, HIGH[2] / 255, HIGH[3] / 255)
    if ls >= 0.4 and hs >= 0.4 then
        local dh = hh - lh
        if dh > 180 then
            dh = dh - 360
        elseif dh <= -180 then
            dh = dh + 360
        end
        local r, g, b = HSVtoRGB(lh + dh / 2, (ls + hs) / 2, (lv + hv) / 2)
        MID = { r * 255, g * 255, b * 255 }
    else
        MID = { (LOW[1] + HIGH[1]) / 2, (LOW[2] + HIGH[2]) / 2, (LOW[3] + HIGH[3]) / 2 }
    end
end

local function Mix(a, b, f)
    return a + (b - a) * f
end

local function Brightest(c)
    return math.max(c[1], c[2], c[3])
end

local function CustomColour(t)
    local from, to, f
    if t < 0.5 then
        from, to, f = LOW, MID, t / 0.5
    else
        from, to, f = MID, HIGH, (t - 0.5) / 0.5
    end

    local r = Mix(from[1], to[1], f) / 255
    local g = Mix(from[2], to[2], f) / 255
    local b = Mix(from[3], to[3], f) / 255

    -- setel kecerahan (kanal terkuat) ke hasil campuran kecerahan kedua titik, supaya titik tengah
    -- tidak pernah lebih gelap dari kedua ujungnya
    local target = Mix(Brightest(from), Brightest(to), f) / 255
    local m = math.max(r, g, b)
    if m > 0 then
        local k = target / m
        r, g, b = r * k, g * k, b * k
    end
    return r, g, b
end

local function ColourAt(t)
    if t < 0 then t = 0 end
    if t > 1 then t = 1 end

    local r, g, b
    if colourmode == 2 then
        r, g, b = CustomColour(t)
    else
        r, g, b = DefaultColour(t)
    end

    -- lembutkan sedikit ke warna perkamen supaya menyatu dengan HUD DST
    r = r * (1 - SOFTEN) + TAN[1] * SOFTEN
    g = g * (1 - SOFTEN) + TAN[2] * SOFTEN
    b = b * (1 - SOFTEN) + TAN[3] * SOFTEN

    -- gelapkan sesuai pengaturan Colour Brightness: ketiga kanal dikali faktor yang sama, jadi
    -- hue dan perbandingan warnanya tetap, hanya lebih gelap (100% = tidak diubah sama sekali)
    if brightness < 1 then
        r, g, b = r * brightness, g * brightness, b * brightness
    end
    return r, g, b
end

------------------------------------------------------------------
-- Durability bar
--
-- Semua bagian digambar dari tekstur putih polos (images/cp_bar; bentuk Rounded / Square memakai cp_pill / cp_sq) yang diwarnai lewat kode:
--   1. bingkai     : coklat sangat gelap (atau hitam), seperti bingkai slot inventory
--   2. alur (track): coklat gelap (atau hitam), bagian bar yang kosong
--   3. isi         : warna sesuai durability, di sisi dalam alur
--   4. kilau       : garis putih tipis transparan di tepi isi, memberi kesan mengkilap
-- Bar baru dibuat (lazy) saat item pertama kali tidak 100%, jadi item yang masih utuh tidak
-- memakan widget sama sekali.
-- Semua ukuran/posisi di bawah bisa disetel ulang dari screenshot.
------------------------------------------------------------------
local BAR_LENGTH = 52        -- panjang alur (satuan layar)
local FRAME = 2              -- tebal bingkai di sekeliling alur
local TILE_HALF = 32         -- setengah ukuran slot inventory
local MARGIN = 2             -- jarak bar dari tepi slot (makin besar = bar makin naik)

local FRAME_COLOUR = { 0.09, 0.06, 0.03 }
local TRACK_COLOUR = { 0.22, 0.15, 0.09 }

-- Ketebalan alur dan isi (tipis / default / tebal)
local THICKNESS = {
    { track = 6, fill = 5 },      -- 1 Thin
    { track = 8, fill = 6.5 },     -- 2 Normal
    { track = 12, fill = 10 },    -- 3 Thick
}
local TT = THICKNESS[thickness].track
local TF = THICKNESS[thickness].fill
local TH = math.max(1, math.floor(TF * 0.4))   -- tebal kilau

local vertical = (position == 2 or position == 3)

-- Pusat bar dan arah "ke dalam slot" (isi menempel di sisi dalam, sisi luar tersisa gelap)
local CX, CY, IX, IY = 0, 0, 0, 0
if position == 1 then
    CX, CY = 0, -TILE_HALF + MARGIN + FRAME + TT / 2
    IX, IY = 0, 1
elseif position == 4 then
    CX, CY = 0, TILE_HALF - MARGIN - FRAME - TT / 2
    IX, IY = 0, -1
elseif position == 2 then
    CX, CY = TILE_HALF - MARGIN - FRAME - TT / 2, 0
    IX, IY = -1, 0
else
    CX, CY = -(TILE_HALF - MARGIN - FRAME - TT / 2), 0
    IX, IY = 1, 0
end

-- Panjang isi (0 - BAR_LENGTH) dan posisi warna (0 - 1) untuk persen tertentu (0 - 1).
local function BarFill(percent)
    if percent <= 0 then
        return 0, 0
    end
    if precision == 0 then
        local len = BAR_LENGTH * percent
        if len < 1 then len = 1 end
        return len, percent
    end
    local n = math.ceil(percent * precision - 0.000001)
    if n < 1 then n = 1 end
    if n > precision then n = precision end
    return BAR_LENGTH * n / precision, (n - 0.5) / precision
end

local barfailed = false
local barlogged = false

local function MakeImage(self, r, g, b, a, shape, nofallback)
    local ok, img = false, nil
    if shape ~= nil then
        local atlas = (string.sub(shape, 1, 2) == "sq") and "images/cp_sq.xml" or "images/cp_pill.xml"
        ok, img = pcall(Image, atlas, shape)
    end
    if (not ok or img == nil) and not nofallback then
        ok, img = pcall(Image, "images/cp_bar.xml", "white.tex")   -- cadangan: kotak polos
    end
    if not ok or img == nil then
        return nil
    end
    img = self:AddChild(img)
    img:SetClickable(false)
    img:SetTint(r, g, b, a)
    return img
end

local function EnsureBar(self)
    if self.cp_fill ~= nil then
        return true
    end
    if barfailed then
        return false
    end

    -- Gaya Minecraft: persegi polos dari cp_bar (white.tex), alur hitam + isi datar, tanpa kilau dan tanpa cincin
    if WDC.barstyle == 3 then
        local mtrack = MakeImage(self, 0, 0, 0, 1)
        local mfill = mtrack and MakeImage(self, 1, 1, 1, 1)
        if mfill == nil then
            barfailed = true
            print("[Item Status Display] gambar bar gagal dimuat, bar dimatikan (kembali ke teks).")
            if mtrack ~= nil then mtrack:Kill() end
            return false
        end
        local mticks = nil
        if WDC.dividers == 1 then
            mticks = MakeImage(self, 0, 0, 0, 0.5, vertical and "ticksv.tex" or "ticks.tex", true)
        end
        -- alur hitam sedikit lebih besar dari isi; digeser keluar (FRAME - 1) supaya tepi luarnya sejajar dengan gaya lain
        local bw, bh = BAR_LENGTH + 2, TT + 2
        local tw, th = BAR_LENGTH, TT - 2
        if vertical then
            bw, bh = bh, bw
            tw, th = th, tw
        end
        local bx, by = CX - IX * (FRAME - 1), CY - IY * (FRAME - 1)
        mtrack:SetSize(bw, bh)
        mtrack:SetPosition(bx, by, 0)
        if mticks ~= nil then
            mticks:SetSize(tw, th)
            mticks:SetPosition(bx + IX * 2, by + IY * 2, 0)
        end
        self.cp_frame = mtrack
        self.cp_track = mtrack
        self.cp_fill = mfill
        self.cp_shine = nil
        self.cp_ticks = mticks
        if not barlogged then
            barlogged = true
            WDC.ilog("[Item Status Display] bar pertama berhasil dibuat (gaya Minecraft).")
        end
        return true
    end

    -- nama texture: [sq]pill / inner / ring, ditambah "v" untuk bar samping
    local p = (WDC.barstyle == 2) and "sq" or ""
    local o = vertical and "v.tex" or ".tex"
    local pill = p .. "pill" .. o
    local inner = p .. "inner" .. o
    local ring = p .. "ring" .. o
    local TRACK_ALPHA = 0.85   -- 1 = pekat, makin kecil makin transparan
    -- urutan gambar: alur -> isi -> kilau -> bingkai cincin (di atas isi, jadi isi tidak bisa keluar) -> garis bagi
    local track = MakeImage(self, TRACK_COLOUR[1], TRACK_COLOUR[2], TRACK_COLOUR[3], TRACK_ALPHA, inner)
    local fill = track and MakeImage(self, 1, 1, 1, 1, pill)
    local shine = fill and MakeImage(self, 1, 1, 1, 0.34)
    local frame = shine and MakeImage(self, FRAME_COLOUR[1], FRAME_COLOUR[2], FRAME_COLOUR[3], 1, ring)
    if frame == nil then
        barfailed = true
        print("[Item Status Display] gambar bar gagal dimuat, bar dimatikan (kembali ke teks).")
        if track ~= nil then track:Kill() end
        if fill ~= nil then fill:Kill() end
        if shine ~= nil then shine:Kill() end
        return false
    end
    -- garis bagi 25/50/75% (paling atas); kalau gambarnya gagal dimuat, bar tetap jalan tanpa garis
    local ticks = nil
    if WDC.dividers == 1 then
        ticks = MakeImage(self, 0, 0, 0, 0.5, vertical and "ticksv.tex" or "ticks.tex", true)
    end

    -- alur dan bingkai sama ukuran (alur menyelip 1 px di bawah cincin, jadi tanpa celah)
    local fw, fh = BAR_LENGTH + FRAME * 2, TT + FRAME * 2
    local tw, th = BAR_LENGTH, TT
    if vertical then
        fw, fh = fh, fw
        tw, th = th, tw
    end
    track:SetSize(fw, fh)
    frame:SetSize(fw, fh)
    track:SetPosition(CX, CY, 0)
    frame:SetPosition(CX, CY, 0)
    if ticks ~= nil then
        ticks:SetSize(tw, th)
        ticks:SetPosition(CX, CY, 0)
    end

    self.cp_frame = frame
    self.cp_track = track
    self.cp_fill = fill
    self.cp_shine = shine
    self.cp_ticks = ticks

    if not barlogged then
        barlogged = true
        WDC.ilog("[Item Status Display] bar pertama berhasil dibuat.")
    end
    return true
end

local function HideBar(self)
    if self.cp_fill ~= nil then
        self.cp_frame:Hide()
        self.cp_track:Hide()
        self.cp_fill:Hide()
        if self.cp_shine ~= nil then self.cp_shine:Hide() end
        if self.cp_ticks ~= nil then self.cp_ticks:Hide() end
    end
end

local function ShowBar(self, len, r, g, b)
    self.cp_frame:Show()
    self.cp_track:Show()
    if self.cp_ticks ~= nil then self.cp_ticks:Show() end
    if len <= 0 then
        self.cp_fill:Hide()
        if self.cp_shine ~= nil then self.cp_shine:Hide() end
        return
    end

    -- Gaya Minecraft: isi datar mulai dari ujung alur, ujung kanan tepat di garis bagi
    if WDC.barstyle == 3 then
        local mlen = math.max(2, math.min(len, BAR_LENGTH))
        local malong = -BAR_LENGTH / 2 + mlen / 2
        local bx, by = CX - IX * (FRAME - 1), CY - IY * (FRAME - 1)
        if vertical then
            self.cp_fill:SetSize(TT - 2, mlen)
            self.cp_fill:SetPosition(bx + IX * 2, by + malong, 0)
        else
            self.cp_fill:SetSize(mlen, TT - 2)
            self.cp_fill:SetPosition(bx + malong, by + IY * 2, 0)
        end
        self.cp_fill:SetTint(r, g, b, 1)
        self.cp_fill:Show()
        return
    end

    -- ujung kanan isi tepat di garis bagi (25/50/75%), ujung kiri masuk 0,4 unit dari ujung alur
    local x0 = 0.4
    local right = math.min(len, BAR_LENGTH - x0)
    local flen = math.max(2.5, right - x0)         -- minimum kecil: durability nyaris habis tetap terlihat
    local along = -BAR_LENGTH / 2 + x0 + flen / 2
    local capw = (WDC.barstyle == 2) and 3 or TF   -- lebar ujung melengkung isi (kilau berhenti sebelum ujung)
    local slen = flen - capw
    local shineOff = (TF - TH) / 2 - 0.5

    if vertical then
        self.cp_fill:SetSize(TF, flen)
        self.cp_fill:SetPosition(CX, CY + along, 0)
        self.cp_shine:SetSize(TH, math.max(1, slen))
        self.cp_shine:SetPosition(CX + IX * shineOff, CY + along, 0)
    else
        self.cp_fill:SetSize(flen, TF)
        self.cp_fill:SetPosition(CX + along, CY, 0)
        self.cp_shine:SetSize(math.max(1, slen), TH)
        self.cp_shine:SetPosition(CX + along, CY + IY * shineOff, 0)
    end
    self.cp_fill:SetTint(r, g, b, 1)
    self.cp_fill:Show()
    if slen >= 1 then
        self.cp_shine:Show()
    else
        self.cp_shine:Hide()
    end
end

------------------------------------------------------------------
-- Mode Points: angka durability
--
-- Sumber angka, dicoba berurutan (semuanya murni sisi klien, tidak ada listener atau OnUpdate baru;
-- kode ini hanya jalan di dalam ItemTile:SetPercent yang dipanggil game saat persen item berubah):
--   1. Komponen item (finiteuses.current / armor.condition). Hanya ada kalau server satu proses
--      dengan klien. Hanya DIBACA, tidak pernah diubah, jadi tidak ada risiko desync.
--   2. Matematika terbalik: persen dari game x jumlah maksimum di database TUNING, dicari lewat
--      nama prefab. Contoh: armorwood, 50% x TUNING.ARMORWOOD (315) = 157.5 -> dibulatkan 158.
--      Persen dari game berupa bilangan bulat (1% per langkah), jadi untuk item bermaksimum
--      di atas 100 hasilnya bisa meleset sekitar setengah dari (maksimum / 100) poin.
--   3. Kalau prefab tidak punya data di TUNING (mis. item dari mod lain), atau durability-nya habis
--      karena waktu seperti payung, item tampil sebagai persen.
------------------------------------------------------------------
local pointslogged = false

-- Isi manual kalau log menunjukkan prefab yang perlu angka maksimum tapi tidak ditemukan di TUNING.
-- Format: prefab = angka maksimum. Contoh: armorwood = 315,
local MAXPOINTS_OVERRIDE = {
    -- Item karakter
    wortox_souljar = 40,            -- Soul Jar: kapasitas 40 jiwa (wiki); angka yang tampil = jumlah jiwa
    wx78_drone_zap_remote = 100,    -- ZAPDRONE_USES (TUNING.SKILLS.WX78)
    wortox_nabbag = 200,            -- NABBAG_USES (TUNING.SKILLS.WORTOX)
    pocketwatch_weapon = 96,        -- Alarming Clock (wiki)
    spiderden_bedazzler = 5,        -- 100 / BEDAZZLER_USE_AMOUNT 20
    spider_whistle = 40,            -- 100 / SPIDER_WHISTLE_USE_AMOUNT 2.5
    waxwelljournal = 20,       -- Codex Umbra
    -- Dumbbell Wolfgang (100 / DUMBBELL_CONSUMPTION_* di tuning.lua, dibulatkan ke atas)
    dumbbell = 125,
    dumbbell_golden = 200,
    dumbbell_bluegem = 334,
    dumbbell_marble = 334,
    dumbbell_redgem = 334,
    dumbbell_gem = 500,
    armorskeleton = 16,        -- Bone Armor
    eyemaskhat = 315,          -- Eye Mask: durability armor 315 (wiki), bukan durasi hari
    goldenpitchfork = 800,     -- Snazzy Pitchfork: 4 x 200 (wiki; GOLDENTOOLFACTOR = 4)
    goldenaxe = 400,           -- Luxury Axe: 4 x 100
    goldenpickaxe = 132,       -- Opulent Pickaxe: 4 x 33
    goldenshovel = 100,        -- Regal Shovel: 4 x 25
    golden_farm_hoe = 100,     -- Splendid Garden Hoe: 4 x 25
    -- Dayung (TUNING.BOAT.OARS.*.USES) dan Pocket Scale (TUNING.POCKETSCALE_USES)
    oar = 500,
    oar_driftwood = 400,
    yotd_oar = 400,
    oar_monkey = 500,
    malbatross_beak = 1500,
    pocket_scale = 100,
    -- Tools panas (Ardent Axe dkk): 4 durability
    fumaroleaxe = 4,
    fumarolepickaxe = 4,
    fumaroleshovel = 4,
    fumarolehammer = 4,
    fumarole_farm_hoe = 4,
    -- Pearl's Tea (10 uses)
    hermitcrabtea_petals = 10,
    hermitcrabtea_petals_evil = 10,
    hermitcrabtea_foliage = 10,
    hermitcrabtea_forgetmelots = 10,
    hermitcrabtea_firenettles = 10,
    hermitcrabtea_tillweed = 10,
    hermitcrabtea_moon_tree_blossom = 10,
    hermitcrabtea_succulent_picked = 10,

    -- Winter's Feast (180 uses)
    berrysauce = 180,
    bibingka = 180,
    cabbagerolls = 180,
    festivefish = 180,
    gravy = 180,
    latkes = 180,
    lutefisk = 180,
    mulleddrink = 180,
    panettone = 180,
    pavlova = 180,
    pickledherring = 180,
    polishcookie = 180,
    pumpkinpie = 180,
    roastturkey = 180,
    stuffing = 180,
    sweetpotato = 180,
    tamales = 180,
    tourtiere = 180,
}
-- Prefab yang SELALU tampil sebagai persen walaupun TUNING punya angka untuknya. Isi manual bila perlu.
-- Format: prefab = true. Contoh: umbrella = true,
local PERCENT_ONLY = {
    armorslurper = true,   -- Belt of Hunger: habis karena waktu (8 hari), bukan poin armor; tampil sebagai durasi lewat TIME_MANUAL
}

-- Item yang durability-nya habis karena waktu (dipakai di badan, bukan karena dipukul/dipakai kerja)
-- punya kunci TUNING berbasis waktu atau bahan bakar. Item seperti itu selalu tampil persen.
-- Contoh nyata: UMBRELLA punya UMBRELLA_USES = 20 tapi sebenarnya habis lewat UMBRELLA_PERISHTIME.
local TIME_BASED_SUFFIXES = { "_PERISHTIME", "_FUEL", "_FUEL_MAX", "_MAXFUEL", "_FUELTIME", "_LIGHTTIME" }


-- Alias prefab -> kunci TUNING untuk item yang nama prefab-nya TIDAK sama dengan nama kuncinya.
-- Semua kunci di bawah sudah dicek ada di tuning.lua milikmu. Tanda "dugaan" = nama prefab dari ingatan,
-- cocokkan dengan log dan angka di game (item baru harus tampil sebesar maksimum yang tertulis).
local POINTS_ALIAS = {
    mask_princesshat = "MASK_PRINCESSHAT",                 -- Princess Costume (105)
    costume_princess_body = "COSTUME_PRINCESS_BODY",       -- Princess Costume (105)
    mask_sagehat = "SHADOWTHRALL_PARASITE_MASK_ARMOR",     -- Sage's Masque (2100)
    mask_halfwithat = "SHADOWTHRALL_PARASITE_MASK_ARMOR",  -- Halfwit's Masque (2100)
    mask_toadyhat = "SHADOWTHRALL_PARASITE_MASK_ARMOR",    -- Toady's Masque (2100)
    tentaclespike = "SPIKE_USES",                -- Tentacle Spike (100)
    spear_wathgrithr = "WATHGRITHR_SPEAR_USES",  -- Battle Spear (200)
    staff_tornado = "TORNADOSTAFF_USES",         -- Weather Pain (15)
    armorwagpunk = "ARMORPUNK",                  -- Warbis Armor
    firepen = "FIREPEN_MAXUSES",                 -- Fire Pen (10)
    sewing_kit = "SEWINGKIT_USES",               -- Sewing Kit (5)
    heatrock = "HEATROCK_NUMUSES",               -- Heat Stone (8)
    dumbbell_heat = "DUMBBELL_HEAT_MAX_USES",    -- Thermbell
    nonslipgritboosted = "NONSLIPGRITBOOSTED_NUMBER_OF_POOLS",   -- Boosted Non-Slip Grit (25)
    soil_amender_fermented = "SOILAMENDER_FERMENTED_USES",       -- Fermented Soil Amender (5)
    archive_resonator_item = "ARCHIVE_RESONATOR",                -- tabel { USES = 10 }
    portabletent_item = "PORTABLE_TENT_USES",                    -- Portable Tent (10)
    armor_lunarplant_husk = "ARMOR_LUNARPLANT",                  -- Husk Armor, kondisi sama dengan armor_lunarplant (830)
    amulet = "REDAMULET_USES",                   -- Life Giving Amulet (20)
    icestaff = "ICESTAFF_USES",                  -- Ice Staff (20)
    icestaff2 = "ICESTAFF_USES",                 -- Flash Freeze Staff (20)
    icestaff3 = "ICESTAFF_USES",                 -- Deep Freeze Staff (20)
    -- Buku Wickerbottom: BOOK_USES_SMALL = 3, BOOK_USES_LARGE = 5 (tuning.lua)
    book_birds = "BOOK_USES_SMALL",
    book_bees = "BOOK_USES_SMALL",
    book_moon = "BOOK_USES_SMALL",
    book_horticulture_upgraded = "BOOK_USES_SMALL",
    book_fire = "BOOK_USES_SMALL",
    book_research_station = "BOOK_USES_SMALL",
    book_fish = "BOOK_USES_SMALL",
    book_light = "BOOK_USES_SMALL",
    book_horticulture = "BOOK_USES_LARGE",
    book_silviculture = "BOOK_USES_LARGE",
    book_web = "BOOK_USES_LARGE",
    book_brimstone = "BOOK_USES_LARGE",       -- buku petir
    book_tentacles = "BOOK_USES_LARGE",
    book_sleep = "BOOK_USES_LARGE",
    book_temperature = "BOOK_USES_LARGE",
    book_rain = "BOOK_USES_LARGE",
    book_gardening = "BOOK_USES_LARGE",
    book_light_upgraded = "BOOK_USES_LARGE",
    moonglassaxe = "AXE_USES",                   -- Moon Glass Axe: memakai angka dasar kapak (100)
    birdtrap = "TRAP_USES",                      -- Bird Trap (8)
    fishingnet = "FISHING_NET_USES",             -- Fishing Net (22) sekedar masukin aja waalupun ga resmi ada di ingame wkwkwk
    farm_plow_item = "FARM_PLOW_USES",           -- Farm Plow (4)

}

-- Kalau sebuah prefab tidak ketemu angka maksimumnya, log akan mencantumkan semua kunci TUNING yang
-- mengandung kata di bawah ini (sekali per sesi). Format: prefab = "KATA",
local DIAG_TOKENS = {
}

local pointsmaxcache = {}   -- prefab -> angka maksimum, atau false kalau tidak ada
-- Penanda "perkiraan" khusus armor besar. Hanya tampil kalau WDC.showapprox = true. Ganti karakter ini kalau "~" tidak tampil di font game.
local APPROX_PREFIX = "~"

local pointsisarmor = {} -- prefab -> true/false (diisi sekali oleh FindMaxPoints)

-- Armor = prefab berawalan "armor", ATAU angka maksimumnya berasal dari kunci TUNING bernama ARMOR* / *_ARMOR.
local function IsArmorSource(prefab, note)
    if string.sub(prefab, 1, 5) == "armor" or string.sub(prefab, 1, 5) == "mask_" or string.sub(prefab, 1, 8) == "costume_" or prefab == "eyemaskhat" then
        return true
    end
    local key = type(note) == "string" and string.match(note, "^TUNING%.([%w_]+)") or nil
    if key ~= nil then
        return string.sub(key, 1, 5) == "ARMOR" or string.sub(key, -6) == "_ARMOR"
    end
    return false
end
-- Baca angka maksimum dari satu kunci TUNING. Bisa berupa angka biasa (AXE_USES = 100) atau tabel
-- dengan field USES (GLASSCUTTER = { USES = 75, ... }).
local function ReadMax(key)
    local v = TUNING[key]
    if type(v) == "number" and v >= 1 then
        return v, "TUNING." .. key
    end
    if type(v) == "table" and type(v.USES) == "number" and v.USES >= 1 then
        return v.USES, "TUNING." .. key .. ".USES"
    end
    return nil
end

-- Cari angka maksimum durability sebuah prefab dari TUNING. Urutan:
--   1. PERCENT_ONLY / MAXPOINTS_OVERRIDE / POINTS_ALIAS (manual)
--   2. item berbasis waktu atau bahan bakar -> persen (tidak dihitung)
--   3. pola nama, berurutan:
--        <PREFAB>_USES              alat dan senjata (AXE_USES, WHIP_USES, ...)
--        <PREFAB>_ARMOR             perisai (SHIELDOFTERROR_ARMOR, WATHGRITHR_SHIELD_ARMOR)
--        ARMOR_<PREFAB>             topi berzirah (ARMOR_FOOTBALLHAT, ARMOR_RUINSHAT, ...)
--        ARMOR_<NAMA>_HAT           topi bergaya garis bawah (voidclothhat -> ARMOR_VOIDCLOTH_HAT)
--        <PREFAB>, tanpa "_"        khusus prefab berawalan "armor" (armorwood -> ARMORWOOD,
--                                   armor_bramble -> ARMORBRAMBLE, armor_sanity -> ARMOR_SANITY)
--        TUNING.<PREFAB>.USES       item bergaya tabel (GLASSCUTTER, GNARWAIL_HORN, SHADOW_BATTLEAXE, ...)
-- Hasil (termasuk "tidak ada") di-cache dan dicatat sekali di log.
local function FindMaxPoints(prefab)
    local cached = pointsmaxcache[prefab]
    if cached ~= nil then
        return cached or nil
    end

    local found, note = nil, nil
    local up = string.upper(prefab)

    if PERCENT_ONLY[prefab] then
        note = "ditandai persen saja (PERCENT_ONLY)"
    else
        local override = MAXPOINTS_OVERRIDE[prefab]
        if type(override) == "number" and override >= 1 then
            found, note = override, "override manual"
        elseif TUNING ~= nil then
            -- alias manual lebih dulu
            local alias = POINTS_ALIAS[prefab]
            if alias == nil and string.sub(prefab, 1, 11) == "wx78module_" then
                alias = "WX78_MODULE_USES"   -- semua chip WX-78 memakai kunci yang sama (4 pemakaian)
            end
            if type(alias) == "table" then
                for i = 1, #alias do
                    found, note = ReadMax(alias[i])
                    if found ~= nil then
                        break
                    end
                end
            elseif alias ~= nil then
                found, note = ReadMax(alias)
            end

            -- item berbasis waktu/bahan bakar -> persen
            if found == nil and alias == nil then
                for i = 1, #TIME_BASED_SUFFIXES do
                    if TUNING[up .. TIME_BASED_SUFFIXES[i]] ~= nil then
                        note = "berbasis waktu (TUNING." .. up .. TIME_BASED_SUFFIXES[i] .. ")"
                        break
                    end
                end
            end

            -- pola nama
            if found == nil and note == nil then
                local candidates = { up .. "_USES", up .. "_ARMOR", "ARMOR_" .. up }
                if string.sub(prefab, -3) == "hat" and #up > 3 then
                    candidates[#candidates + 1] = "ARMOR_" .. string.sub(up, 1, #up - 3) .. "_HAT"
                end
                if string.sub(prefab, 1, 5) == "armor" then
                    candidates[#candidates + 1] = up
                    candidates[#candidates + 1] = (string.gsub(up, "_", ""))
                end
                for i = 1, #candidates do
                    found, note = ReadMax(candidates[i])
                    if found ~= nil then
                        break
                    end
                end

                -- item bergaya tabel: TUNING.<PREFAB> = { USES = ... } (hanya tabel, bukan angka biasa)
                if found == nil then
                    local t = TUNING[up]
                    if type(t) == "table" and type(t.USES) == "number" and t.USES >= 1 then
                        found, note = t.USES, "TUNING." .. up .. ".USES"
                    end
                end
            end
        end
    end

    pointsmaxcache[prefab] = found or false
    pointsisarmor[prefab] = (found ~= nil and IsArmorSource(prefab, note)) or false
    if found ~= nil then
        WDC.ilog("[Item Status Display] points " .. prefab .. ": maksimum " .. found .. " dari " .. note)
    else
        WDC.ilog("[Item Status Display] points " .. prefab .. ": tampil persen" .. (note ~= nil and (" - " .. note) or " - tidak ada data maksimum"))
        local token = DIAG_TOKENS[prefab]
        if token ~= nil and TUNING ~= nil then
            for key, val in pairs(TUNING) do
                if type(key) == "string" and string.find(key, token, 1, true) ~= nil then
                    WDC.ilog("[Item Status Display]   kunci TUNING mirip " .. prefab .. ": " .. key .. " = " .. tostring(val))
                end
            end
        end
    end
    return found
end

-- Persen persis (float 0-1) yang dikirim server lewat variabel jaringan cp_exact di entity inventoryitem_classified.
-- nil bila server dunia tidak menjalankan mod ini atau datanya belum ada.
WDC.exact = function(item)
    local rep = item ~= nil and item.replica ~= nil and item.replica.inventoryitem or nil
    local c = rep ~= nil and rep.classified or nil
    local nv = c ~= nil and c.cp_exact or nil
    if nv == nil then
        return nil
    end
    local ok, v = pcall(function() return nv:value() end)
    if ok and type(v) == "number" and v >= 0 and v <= 1.001 then
        if not WDC.exactlogged then
            WDC.exactlogged = true
            WDC.ilog("[Item Status Display] persen persis dari server aktif: " .. tostring(item.prefab) .. " = " .. string.format("%.4f", v))
        end
        return v
    end
    return nil
end
-- Persen persis item berbahan bakar lewat replica fueled (net_float). DIMATIKAN secara default: pada uji coba
-- hitung mundur justru lebih berayun. Diduga float ini (entity item) dan persen bulat (entity
-- inventoryitem_classified) tidak dijamin tiba bersamaan. Ubah WDC.usefuelexact jadi true hanya untuk percobaan.
WDC.usefuelexact = false
WDC.fuelexact = function(item, percent)
    if not WDC.usefuelexact then
        return nil
    end
    local rep = item ~= nil and item.replica ~= nil and item.replica.fueled or nil
    if rep == nil or type(percent) ~= "number" then
        return nil
    end
    local ok, v = pcall(function() return rep:GetPercent() end)
    if ok and type(v) == "number" and v >= 0 and v <= 1.001 and math.abs(v - percent) <= 0.0051 then
        return v
    end
    return nil
end

local function PointsValue(item, percent)
    if item == nil or type(percent) ~= "number" then
        return nil, false
    end

    -- 1) angka asli dari komponen, bila tersedia (server satu proses dengan klien). Hanya dibaca.
    local comps = item.components
    if comps ~= nil and item.prefab ~= "wortox_souljar" then
        local armor = comps.armor
        if armor ~= nil and type(armor.condition) == "number" then
            return math.max(0, armor.condition), false
        end
        local uses = comps.finiteuses
        if uses ~= nil and type(uses.current) == "number" then
            return math.max(0, uses.current), false
        end
    end

    -- 2) persen x maksimum. Game mengirim persen = bulat(100 x sisa) / 100 (dibulatkan ke terdekat),
    --    jadi persen x maksimum adalah titik tengah rentang yang mungkin = tebakan terbaik.
    local prefab = item.prefab
    if type(prefab) == "string" and percent <= 1 then
        local max = FindMaxPoints(prefab)
        if max ~= nil then
            -- persen asli dari server (bila ada) menggantikan persen yang dibulatkan ke 1%
            local exact = WDC.exact(item)
            if exact ~= nil and math.abs(exact - percent) > 0.0075 then
                exact = nil    -- tidak cocok dengan persen yang diterima: data basi, abaikan
            end
            local pct = exact or percent
            -- armor besar (> 100 poin) yang belum penuh dan belum rusak, dan angkanya tebakan (bukan angka persis server)
            local isbig = exact == nil and pointsisarmor[prefab] == true and max > 100 and percent > 0 and percent < 0.995
            -- Zona kritis: game membatasi persen minimal 1% selama armor belum rusak, jadi tampil 1% bisa berarti
            -- sisa 0 sampai 1,5%. Pakai titik tengah rentang itu (0,75%) supaya armor hampir hancur tidak tampak lebih awet.
            if isbig and percent < 0.0105 then
                pct = 0.0075
            end
            return math.max(0, pct * max), isbig and WDC.showapprox == true
        end
    end

    -- 3) tidak ada datanya: pemanggil menampilkan persen
    return nil, false
end

-- Pengali ukuran angka points terhadap pengaturan ukuran (1.0 = persis sesuai pengaturan).
local POINTS_BOOST = 1.2
-- Cadangan: setengah lebar tanda "~" (satuan lokal teks) kalau lebar teks tidak bisa diukur.
local APPROX_FALLBACK_SHIFT = 8

local function TextWidth(txt)
    local ok, w = pcall(txt.GetRegionSize, txt)
    if ok and type(w) == "number" and w > 0 then
        return w
    end
    return nil
end

local function ShowPoints(self, value, approx)
    if self.percent ~= nil and self.percent.cp_plus ~= nil then
        self.percent.cp_plus:Hide()
    end
    if type(value) ~= "number" or value ~= value or value < 0 then
        value = 0
    end
    local n = math.floor(value + 0.5)
    if value > 0 and n < 1 then n = 1 end
    local digits = n .. ""
    -- Chip WX-78: dengan skill "Right To Modify" chip kehilangan 12,5% (0,5 pemakaian) saat dicabut,
    -- jadi angkanya tampil dalam kelipatan 0,5 (4, 3.5, 3, 2.5, ...).
    local it = self.item
    if it ~= nil and type(it.prefab) == "string" and string.sub(it.prefab, 1, 11) == "wx78module_" then
        local h = math.floor(value * 2 + 0.5) / 2
        if value > 0 and h < 0.5 then h = 0.5 end
        digits = (h == math.floor(h)) and (math.floor(h) .. "") or string.format("%.1f", h)
    end
    local text = approx and (APPROX_PREFIX .. digits) or digits

    -- ukuran: teks panjang dikecilkan sedikit supaya tetap muat di slot
    local len = #text
    local s = pointsscale * POINTS_BOOST
    if len >= 5 then
        s = s * 0.78
    elseif len == 4 then
        s = s * 0.92
    end
    self.percent:SetScale(s, s, 1)

    -- Dengan "~", teks digeser ke kiri sebesar setengah lebar "~" supaya ANGKANYA tetap di posisi tengah
    -- (tanda "~" menggantung di sisi kiri angka).
    local shift = 0
    if approx then
        self.percent:SetString(digits)
        local wd = TextWidth(self.percent)
        self.percent:SetString(text)
        local wt = TextWidth(self.percent)
        if wd ~= nil and wt ~= nil and wt > wd then
            shift = (wt - wd) / 2
        else
            shift = APPROX_FALLBACK_SHIFT
        end
    else
        self.percent:SetString(text)
    end

    -- posisi asli teks persen diingat sekali, atas = cermin vertikal dari posisi bawah
    if self.cp_text_pos == nil then
        local pos = self.percent:GetPosition()
        self.cp_text_pos = { pos.x, pos.y, pos.z }
    end
    local p = self.cp_text_pos
    local x = p[1] - shift * s
    if pointsposition == 2 then
        self.percent:SetPosition(x, -p[2], p[3])
    else
        self.percent:SetPosition(x, p[2], p[3])
    end
    self.cp_points = true
end

-- Kembalikan posisi/skala teks ke perilaku persen jika item ini sebelumnya sempat tampil sebagai angka.
local function RestoreText(self)
    if self.percent ~= nil and self.percent.cp_plus ~= nil then
        self.percent.cp_plus:Hide()
    end
    if self.cp_text_pos ~= nil then
        local p = self.cp_text_pos
        self.percent:SetPosition(p[1], p[2], p[3])
    end
    if self.cp_points then
        self.cp_points = false
        self.percent:SetScale(textscale, textscale, 1)
    end
end
------------------------------------------------------------------
-- Mode Points: sisa waktu untuk item berbasis waktu / bahan bakar
--
-- Item yang durability-nya habis karena waktu (lampu, payung, topi, rompi, amulet bahan bakar, dll)
-- tidak punya "poin", jadi di mode Points ditampilkan sebagai sisa waktu:
--   * Lampu (lantern, torch, miner hat, ...) : selalu menit+detik tanpa spasi, mis. 7m48s, 45s
--   * Selain lampu                           : >= 1 hari DST -> hari desimal, mis. 4.5d
--                                              <  1 hari DST -> menit+detik, mis. 3m20s
-- Sumber angka: persen dari game x waktu maksimum di TUNING (dicari lewat nama prefab). Murni sisi klien.
-- Aturan di atas berlaku untuk Detailed / item yang sedang dipakai. Format Simple di inventory (tanpa "+"):
--   < 1 menit detik (45s); lampu / item pendek / < 1 hari DST menit bulat (7m); >= 1 hari DST hari bulat (24d).
--
-- Hitung mundur lokal (hanya lampu yang sedang terpakai): persen dari server datang tiap 1% (bisa 4-6 detik
-- sekali), jadi di antara dua pembaruan angkanya dikurangi sendiri tiap 1 detik memakai GetTime().
-- Tiap pembaruan resmi dari server, angkanya disinkronkan ulang. Timer hanya ada di slot lampu yang
-- terdeteksi sedang berkurang (persen turun) dan dihentikan otomatis bila tidak ada pembaruan > 12 detik.
-- Lampu yang tidak sedang dipakai (di luar slot equip) tidak terbakar, jadi hitung mundurnya dibekukan lalu
-- dilanjutkan saat dipasang lagi. Torch dan Lighter (WDC.torchlike) lajunya berubah karena hujan: faktor hujannya
-- dihaluskan (WDC.raintau), selisih dengan data server diserap pelan (WDC.lampslew), dan refresh dijadwalkan
-- tepat saat angka detik berganti. Tidak ada OnUpdate per frame.
------------------------------------------------------------------
local TIME_STALE = 12   -- detik tanpa pembaruan server sebelum hitung mundur lokal berhenti

-- Saat server mengirim persen baru (turun 1%), sisa waktu sebenarnya persis di batas pembulatan, yaitu
-- (persen + TIME_TICK_EDGE) x waktu maksimum. 0.005 sudah benar: game membulatkan ke persen terdekat
-- (inventoryitem_classified.lua: math.floor(percent * 100 + .5)). Saat persen = 0 (item kosong) edge tidak dipakai,
-- supaya waktu tepat 0 (bukan 0,5% dari waktu penuh).
local TIME_TICK_EDGE = 0.005

-- Prefab yang dianggap lampu (format menit+detik, hitung mundur lokal). Tambah sendiri bila perlu.
local TIME_LAMPS = {
    lantern = true, minerhat = true, torch = true, lighter = true, nightstick = true,
    thurible = true,       -- Thurible (9 menit): bisa dipakai, jadi di inventory tampil "9m" seperti lampu
    yellowamulet = true,   -- Magiluminescence (480 detik, tampil menit+detik, bukan 1.0d)
    blueamulet = true,     -- Chilled Amulet (360 detik)
    purpleamulet = true,   -- Nightmare Amulet (240 detik)
    molehat = true,        -- Moggles / Molehat (720 detik)
    onemanband = true,     -- One-man band (180 detik)
    spiderhat = true,      -- Spiderhat (120 detik)
}

-- Alias prefab -> kunci TUNING untuk item yang nama prefab-nya berbeda dari nama kuncinya.
-- Prefab selain ini dicari otomatis lewat <PREFAB>_LIGHTTIME, <PREFAB>_PERISHTIME, <PREFAB>_FUEL.
-- Tanda "dugaan" = nama prefab dari ingatan; cocokkan dengan log "waktu <prefab>".
local TIME_ALIAS = {
    eyebrellahat = "EYEBRELLA_PERISHTIME",
    earmuffshat = "EARMUFF_PERISHTIME",
    trunkvest_summer = "TRUNKVEST_PERISHTIME",
    trunkvest_winter = "TRUNKVEST_PERISHTIME",
    moonstorm_goggleshat = "MOONSTORM_GOGGLES_PERISHTIME",   -- dugaan
    deserthat = "GOGGLES_PERISHTIME",                        -- dugaan
    polly_rogershat = "POLLY_ROGERS_HAT_PERISHTIME",         -- dugaan
    dragonheadhat = "DRAGONHAT_PERISHTIME",                  -- dugaan
    dragonbodyhat = "DRAGONHAT_PERISHTIME",           -- Lucky Beast Body (dugaan)
    dragontailhat = "DRAGONHAT_PERISHTIME",           -- Beast Tail (dugaan)
    carnival_vest_a = "CARNIVAL_VEST_PERISHTIME",     -- Chirpy Cloak / Capelet / Scarf (5 hari)
    carnival_vest_b = "CARNIVAL_VEST_PERISHTIME",
    carnival_vest_c = "CARNIVAL_VEST_PERISHTIME",
    goggleshat = "GOGGLES_PERISHTIME",                -- Goggles (10 hari)
    monkey_mediumhat = "MONKEY_MEDIUM_HAT_PERISHTIME", -- Captain's Tricorn (6 hari, sesuai wiki)
    monkey_smallhat = "MONKEY_MEDIUM_HAT_PERISHTIME",   -- Pirate's Bandana memakai kunci medium (6 hari), sesuai hats.lua
    salty_doghat = "MONKEY_MEDIUM_HAT_PERISHTIME",    -- Salty Dog's Hat (6 hari menurut wiki; nama prefab dugaan)
    balloonvest = "TOTAL_DAY_TIME",                   -- Inflatable Vest (1 hari menurut wiki)
    balloonhat = "TOTAL_DAY_TIME",                    -- Balloon Hat (1 hari menurut wiki)
    thurible = "THURIBLE_FUEL_MAX",                   -- Thurible (9 menit)
    yots_redlantern = "REDLANTERN_LIGHTTIME",         -- Red Lantern versi YOTS (12 hari); format hari seperti pakaian
    winona_telebrella = "WINONA_TELEBRELLA_MAX_FUEL_TIME",          -- 15 hari
    winona_battery_high_item = "WINONA_BATTERY_HIGH_MAX_FUEL_TIME", -- 6 hari
    balloonspeed = "BALLOON_SPEED_DURATION",          -- Speed Balloon (2 menit, habis terus sejak dibuat)
}

-- Waktu maksimum manual (detik) untuk item yang tidak punya kunci TUNING yang cocok.
-- Catatan: TUNING.NONSLIPGRIT_TOTAL_USE_TIME = 180 detik (3 menit). Angka di bawah (99 detik) dari pengamatanmu;
-- kalau hitungan mundurnya di game terasa meleset, ganti ke: nonslipgrit = TUNING.NONSLIPGRIT_TOTAL_USE_TIME
local TIME_MANUAL = {
    nonslipgrit = 99,                                 -- 1m39s
    bernie_inactive = 7200,                           -- 15 hari (BERNIE_FUEL x 3, laju bahan bakar 1/3)
    winona_battery_low_item = 480,                    -- 1 hari (WINONA_BATTERY_LOW_MAX_FUEL_TIME 180 detik / laju 0.375)
    armorslurper = 3840,                              -- Belt of Hunger: 8 hari (sesuai wiki), format hari seperti pakaian
}

-- Item yang SELALU tampil menit+detik penuh (mis. 8m45s, tanpa tanda "+"), walaupun di inventory
-- dan walaupun waktu totalnya lebih dari 1 hari. Hitung mundur lokal ikut aktif seperti pakaian pendek.
local TIME_FULL = {
    nonslipgrit = true,
    balloonspeed = true,
}
local TIME_KEY_SUFFIXES = { "_LIGHTTIME", "_PERISHTIME", "_FUEL" }

local timemaxcache = {}   -- prefab -> { detik, apakahLampu } atau false
local timetasklogged = false

-- Panjang 1 hari DST dalam detik (480 pada pengaturan standar).
local function DaySeconds()
    local d = TUNING ~= nil and TUNING.TOTAL_DAY_TIME or nil
    if type(d) == "number" and d > 0 then
        return d
    end
    return 480
end

-- Item yang waktu maksimumnya bergantung MUSIM yang sedang berjalan (detik). Dihitung tiap kali, tidak di-cache.
-- Pumpkin Lantern membusuk di tanah: PERISH_MED (10 hari) / (PERISH_GROUND_MULT 1.5 x pengali musim).
--   summer 5,33 hari (42m40s), autumn dan spring 6,67 hari (53m20s), winter 8,89 hari (71m07s), sama dengan wiki.
-- Angka dibaca dari TUNING; kalau tidak ada, dipakai nilai bawaan game (10 hari, 1.5, 1.25, 0.75).
local TIME_SEASONAL = {
    pumpkin_lantern = function(item)
        local function num(v, default)
            return (type(v) == "number" and v > 0) and v or default
        end
        local med = num(TUNING.PERISH_MED, 10 * DaySeconds())
        -- Waktu dasar: host membaca angka asli item. Client menebak dari event: saat Hallowed Nights aktif
        -- lampu dibuat dengan PERISH_SUPERSLOW (40 hari), selain itu PERISH_MED (10 hari).
        local base
        local comps = item ~= nil and item.components or nil
        local per = comps ~= nil and comps.perishable or nil
        if per ~= nil and type(per.perishtime) == "number" and per.perishtime > 0 then
            base = per.perishtime
        else
            local okev, event = pcall(function() return IsSpecialEventActive(SPECIAL_EVENTS.HALLOWED_NIGHTS) end)
            if okev and event == true then
                base = num(TUNING.PERISH_SUPERSLOW, 40 * DaySeconds())
            else
                base = med
            end
        end
        local ground = num(TUNING.PERISH_GROUND_MULT, 1.5)
        -- Game memakai SUHU udara, bukan nama musim: di bawah 0 = pengali winter, di atas OVERHEAT_TEMP = pengali summer.
        local amb = WDC.ambient ~= nil and WDC.ambient(false) or nil
        local mult, label = 1, "normal"
        if amb ~= nil then
            if amb < 0 then
                mult = num(TUNING.PERISH_WINTER_MULT, 0.75)
                label = "dingin"
            elseif amb > num(TUNING.OVERHEAT_TEMP, 70) then
                mult = num(TUNING.PERISH_SUMMER_MULT, 1.25)
                label = "panas"
            end
        end
        if base > med * 1.5 then
            label = label .. " (Hallowed Nights)"
        end
        return base / (ground * mult), label
    end,
}
-- Item yang TIDAK bisa dipakai di slot equipment: diperlakukan seperti item equipped untuk format waktu,
-- jadi di bawah 1 hari tampil menit+detik penuh, selebihnya format hari. Disimpan di WDC (hemat jatah variabel lokal).
WDC.noequip = {
    pumpkin_lantern = true,
    bernie_inactive = true,
    winona_battery_low_item = true,
    winona_battery_high_item = true,
}
-- Koreksi halus hitung mundur Torch/Lighter (item yang lajunya berubah-ubah karena hujan): selisih kecil saat
-- server mengirim persen baru diserap pelan, bukan dilompatkan.
WDC.lampslew = 0.25      -- paling banyak 25% lebih cepat/lambat dari 1 detik per detik
WDC.lampslewmax = 3      -- selisih lebih dari ini (detik) langsung dikoreksi. Isi 0 untuk mematikan koreksi halus.
WDC.raintau = 12     -- detik: seberapa pelan faktor hujan torch/lighter diikuti (makin besar makin halus tapi makin lambat)
WDC.torchlike = { torch = true, lighter = true }   -- koreksi halus + jadwal refresh tepat saat angka detik berganti
WDC.lampslewstep = function(st, dt)
    local off = st.off
    if off == nil or off == 0 then
        return
    end
    local step = dt * WDC.lampslew
    if off > step then
        st.off = off - step
    elseif off < -step then
        st.off = off + step
    else
        st.off = 0
    end
end
WDC.seasonlogged = {}   -- musim yang sudah dicatat di log (satu kali per musim)
-- Waktu maksimum (detik) sebuah item dan apakah ia lampu. nil kalau tidak ada datanya.
local function TimeMax(item)
    local prefab = item ~= nil and item.prefab or nil
    if type(prefab) ~= "string" or TUNING == nil then
        return nil, false, false
    end
    -- item yang waktunya mengikuti musim: dihitung ulang tiap pemanggilan (format hari seperti pakaian)
    local seasonal = TIME_SEASONAL[prefab]
    if seasonal ~= nil then
        local ok, sv, label = pcall(seasonal, item)
        if ok and type(sv) == "number" and sv > 0 then
            label = tostring(label)
            if not WDC.seasonlogged[label] then
                WDC.seasonlogged[label] = true
                WDC.ilog("[Item Status Display] waktu " .. prefab .. ": " .. sv .. " detik untuk suhu " .. label)
            end
            return sv, false, false
        end
        return nil, false, false
    end
    local c = timemaxcache[prefab]
    if c == nil then
        local key, v = TIME_ALIAS[prefab], nil
        if key ~= nil then
            v = TUNING[key]
        elseif TIME_MANUAL[prefab] ~= nil then
            key, v = "manual", TIME_MANUAL[prefab]
        else
            local up = string.upper(prefab)
            for i = 1, #TIME_KEY_SUFFIXES do
                local k = up .. TIME_KEY_SUFFIXES[i]
                local val = TUNING[k]
                if type(val) == "number" and val > 0 then
                    key, v = k, val
                    break
                end
            end
        end

        if type(v) == "number" and v > 0 then
            local islamp = TIME_LAMPS[prefab] == true
            -- pakaian berdurasi pendek: total waktu <= 1 hari (mis. Spider Hat, One Man Band)
            local isshort = (not islamp) and ((TIME_FULL[prefab] == true and 2) or v <= DaySeconds())   -- 2 = selalu penuh (TIME_FULL), true = pendek biasa
            c = { v, islamp, isshort }
            WDC.ilog("[Item Status Display] waktu " .. prefab .. ": " .. v .. " detik dari " .. (key == "manual" and "angka manual" or ("TUNING." .. key))
                .. (islamp and " (lampu)" or (isshort and " (pendek)" or "")))
        else
            c = false
            WDC.ilog("[Item Status Display] waktu " .. prefab .. ": tidak ada data waktu, tampil persen")
        end
        timemaxcache[prefab] = c
    end

    if c then
        local sec = c[1]
        -- Torch dan Lighter: durasi nyata = maksimum / kecepatan habis (skill Wilson hanya untuk torch, hujan untuk keduanya),
        -- hanya saat dipegang (menyala).
        -- Hanya membaca data di client; kalau ada yang gagal, dipakai durasi dasar.
        if prefab == "torch" or prefab == "lighter" then
            local okr, mult = pcall(function()
                local eq = item.replica ~= nil and item.replica.equippable or nil
                if eq == nil or not eq:IsEquipped() then
                    return 1
                end
                local player = ThePlayer
                if player == nil then
                    return 1
                end
                local m = 1
                -- skill Longevity (sama dengan getskillfueleffectmodifier di torch.lua; hanya torch, di lighter.lua efek skill dinonaktifkan)
                local sk = player.components ~= nil and player.components.skilltreeupdater or nil
                local sktun = TUNING.SKILLS
                if prefab == "torch" and sk ~= nil and sktun ~= nil then
                    if sk:IsActivated("wilson_torch_3") and sktun.WILSON_TORCH_3 then
                        m = sktun.WILSON_TORCH_3
                    elseif sk:IsActivated("wilson_torch_2") and sktun.WILSON_TORCH_2 then
                        m = sktun.WILSON_TORCH_2
                    elseif sk:IsActivated("wilson_torch_1") and sktun.WILSON_TORCH_1 then
                        m = sktun.WILSON_TORCH_1
                    end
                    if m ~= 1 and not WDC.torchskilllogged then
                        WDC.torchskilllogged = true
                        WDC.ilog("[Item Status Display] torch: pengali skill Wilson terdeteksi = " .. tostring(m))
                    end
                end
                -- hujan (sama dengan onupdatefueledraining di torch.lua dan lighter.lua): tidak berlaku bila terlindung
                local ws = TheWorld ~= nil and TheWorld.state or nil
                local rain = (ws ~= nil and ws.israining and type(ws.precipitationrate) == "number") and ws.precipitationrate or 0
                local rf = 1    -- faktor hujan (1 = tidak ada efek hujan)
                if rain > 0 then
                    local protected = false
                    local sh = player.replica ~= nil and player.replica.sheltered or nil
                    if sh ~= nil and sh.IsSheltered ~= nil and sh:IsSheltered() then
                        protected = true
                    end
                    if player:HasTag("rainimmunity") or item:HasTag("rainimmunity") then
                        protected = true
                    end
                    if not protected then
                        local rainrate = (prefab == "lighter") and (TUNING.LIGHTER_RAIN_RATE or 1.5) or (TUNING.TORCH_RAIN_RATE or 1.5)
                        rf = 1 + rainrate * rain
                        if not WDC.torchrainlogged then
                            WDC.torchrainlogged = true
                            WDC.ilog("[Item Status Display] torch: hujan mempercepat habisnya torch, pengali total = " .. string.format("%.2f", m * rf))
                        end
                    end
                end
                -- Intensitas hujan naik-turun terus, padahal sisa waktu dihitung dari laju saat ini. Haluskan faktor hujannya
                -- (rata-rata bergerak sekitar WDC.raintau detik) supaya angka waktu tidak berayun. Tanpa hujan: tanpa penghalusan.
                if rf ~= 1 then
                    local tnow = GetTime()
                    local pf, pt = item.cp_rf, item.cp_rft
                    if pf ~= nil and pt ~= nil and tnow - pt < 30 then
                        rf = pf + (rf - pf) * (1 - math.exp(-(tnow - pt) / WDC.raintau))
                    end
                    item.cp_rf, item.cp_rft = rf, tnow
                else
                    item.cp_rf = nil
                end
                m = m * rf
                return m
            end)
            if okr and type(mult) == "number" and mult > 0.05 then
                sec = sec / mult
            end
        end
        return sec, c[2], c[3]
    end
    return nil, false, false
end

-- Waktu statis (tetap berjalan saat game di-pause) dan pengecekan pause. Dibungkus pcall supaya aman
-- bila fungsinya tidak tersedia di versi game ini.
local function RawStaticTime() return GetStaticTime() end
local function RawIsPaused() return TheNet:IsServerPaused() end

local function StaticNow()
    local ok, t = pcall(RawStaticTime)
    if ok and type(t) == "number" then
        return t
    end
    return GetTime()
end

local function IsPaused()
    local ok, paused = pcall(RawIsPaused)
    return ok and paused == true
end

-- Apakah item ini sedang dikenakan (slot equip tangan/badan/kepala). Aman bila replica tidak ada.
local function IsEquippedItem(item)
    local replica = item ~= nil and item.replica or nil
    local eq = replica ~= nil and replica.equippable or nil
    if eq ~= nil and eq.IsEquipped ~= nil then
        local ok, v = pcall(eq.IsEquipped, eq)
        return ok and v == true
    end
    return false
end

-- 168 detik -> "2m48s", 120 detik -> "2m", 5 detik -> "5s". Detik dua digit saat ada menit.
local function FormatMinSec(sec, simple)
    sec = math.floor(sec + 0.5)
    if sec < 0 then sec = 0 end
    local m = math.floor(sec / 60)
    local s = sec - m * 60
    if m <= 0 then
        return s .. "s"
    end

    -- Ringkas: menit saja, tanpa "+" (7m59s -> "7m", 7m00s -> "7m")
    if simple then
        return m .. "m"
    end

    -- Zero-Stripping Menit: Hilangkan 00s jika angka bulat
    if s == 0 then
        return m .. "m"
    end

    return m .. "m" .. (s < 10 and "0" or "") .. s .. "s"
end

-- Hari desimal tanpa spasi: 5 hari -> "5d", 4.9 -> "4.9d".
-- simple = true: hari bulat ke bawah, "+" bila ada sisa yang tidak ditampilkan (24.5 -> "24d+", tepat 20 -> "20d"). Hanya dipakai SpoilFormatTime, yang membuang "+" itu lewat string.gsub. Mode Points TIDAK memakai jalur ini.
local function FormatDays(sec, simple)
    if simple then
        local day = DaySeconds()
        if math.floor(sec + 0.5) % day == 0 then
            return string.format("%dd", math.floor((sec + 0.5) / day))
        end
        return string.format("%dd+", math.floor(sec / day))
    end
    local days = math.floor(sec / DaySeconds() * 10 + 0.5) / 10
    -- Zero-Stripping Hari: Hilangkan desimal jika angka bulat
    if days == math.floor(days) then
        return string.format("%dd", math.floor(days))
    end
    return string.format("%.1fd", days)
end

-- Aturan tampilan:
--   * Detailed (opsi Time Format) atau sedang dipakai (equip): durasi penuh (8m45s, 24.9d).
--   * Simple, di inventory: < 1 menit detik (45s); lampu / item pendek / < 1 hari DST menit bulat ("7m");
--     >= 1 hari DST hari bulat ("24d"). Tidak ada tanda "+".
local function FormatTime(sec, islamp, isshort, isequipped, detailed)
    if sec < 0 then sec = 0 end
    if detailed then
        isequipped = true
    end

    if sec < 60 and not isequipped then
        -- lampu dibulatkan ke terdekat (sama seperti saat dipakai), supaya angka tidak berubah 1 detik saat dipindah slot
        return (islamp and math.floor(sec + 0.5) or math.floor(sec)) .. "s"
    end

    if isequipped then
        if islamp or isshort or sec < DaySeconds() then
            return FormatMinSec(sec)
        end
        return FormatDays(sec)
    end

    -- TIME_FULL (isshort == 2): selalu menit+detik penuh, tanpa "+"
    if isshort == 2 then
        return FormatMinSec(sec)
    end

    if islamp or isshort or sec < DaySeconds() then
        return FormatMinSec(sec, true)
    end
    return math.floor(sec / DaySeconds()) .. "d"   -- Simple: hari bulat ke bawah tanpa "+" (24d, 9d)
end

-- Ukuran dan posisi teks waktu (mengikuti Points Size dan Points Position). Teks lebih panjang dikecilkan.
local function LayoutTime(self, len)
    local s = pointsscale * POINTS_BOOST
    if len >= 6 then
        s = s * 0.66
    elseif len == 5 then
        s = s * 0.78
    elseif len == 4 then
        s = s * 0.92
    end
    self.percent:SetScale(s, s, 1)

    if self.cp_text_pos == nil then
        local pos = self.percent:GetPosition()
        self.cp_text_pos = { pos.x, pos.y, pos.z }
    end
    local p = self.cp_text_pos
    if pointsposition == 2 then
        self.percent:SetPosition(p[1], -p[2], p[3])
    else
        self.percent:SetPosition(p[1], p[2], p[3])
    end
    self.cp_points = true   -- supaya RestoreText mengembalikan posisi/skala bila item kembali tampil persen
    self.cp_timelen = len
end

local function StopTimer(self)
    if self.cp_timetask ~= nil then
        self.cp_timetask:Cancel()
        self.cp_timetask = nil
    end
end

-- Batas lonjakan waktu per langkah (detik): lonjakan besar (app di-background, hitch) tidak dihitung
-- sebagai waktu berjalan.
local TIME_MAX_STEP = 3

-- Tulis teks waktu. Bila teks berakhiran "+", tanda itu digambar kecil di sisi kanan angka. (Saat ini FormatTime tidak menghasilkan "+", jadi cabang ini tidak terpakai.)
function WDC.SetTimeText(txt, str)
    local hasplus = string.sub(str, -1) == "+"
    txt:SetString(hasplus and string.sub(str, 1, -2) or str)
    local plus = txt.cp_plus
    if not hasplus then
        if plus ~= nil then
            plus:Hide()
        end
        return
    end
    if plus == nil then
        local ok, p = pcall(function()
            local Text = require("widgets/text")
            local w = txt:AddChild(Text(NUMBERFONT, 42 * WDC.PLUS_SIZE))
            w:SetString("+")
            w:SetClickable(false)
            return w
        end)
        if not ok or p == nil then
            return
        end
        plus = p
        txt.cp_plus = p
        plus.cp_w = TextWidth(plus) or 10
        local c = txt.cp_col
        if c ~= nil then
            plus:SetColour(c[1], c[2], c[3], 1)
        end
    end
    plus:SetPosition((TextWidth(txt) or 0) / 2 + plus.cp_w / 2 + WDC.PLUS_GAP, 0, 0)
    plus:Show()
end

-- Tampilkan sisa waktu saat ini: nilai sinkron terakhir dari server dikurangi waktu yang sudah berjalan
-- (hanya bila sedang berkurang), tidak pernah lebih rendah dari batas bawah persen berikutnya.
-- Status hitung mundur disimpan di ITEM (item.cp_ts), bukan di slot, jadi tidak hilang saat slot dibuat
-- ulang (item dipindah, dipakai, game di-pause lalu dilanjutkan).
local function RenderTime(self)
    local st = self.cp_ts
    if self.percent == nil or st == nil or st.max == nil then
        StopTimer(self)
        return
    end

    local now, sim = StaticNow(), GetTime()

    if st.draining then
        local gap = now - (st.lastnow or now)
        if gap > st.stale then
            -- lama tidak dirender dan tidak ada pembaruan server: anggap berhenti terpakai, bekukan nilai terakhir
            st.base = math.max(st.floor, st.base - st.elapsed)
            st.elapsed = 0
            st.draining = false
            StopTimer(self)
        else
            -- waktu berjalan = yang terkecil antara waktu simulasi dan waktu statis; saat game di-pause tidak dihitung
            local dt = math.min(sim - (st.lastsim or sim), gap)
            if dt < 0 then
                dt = 0
            elseif dt > TIME_MAX_STEP then
                dt = TIME_MAX_STEP
            end
            if not IsPaused() then
                st.elapsed = st.elapsed + dt
                WDC.lampslewstep(st, dt)
            end
            if st.elapsed > st.stale then
                -- tidak ada pembaruan server: item berhenti terpakai (dilepas/dimatikan). Bekukan di nilai terakhir.
                st.base = math.max(st.floor, st.base - st.stale)
                st.elapsed = 0
                st.draining = false
                StopTimer(self)
            end
        end
    end
    st.lastnow, st.lastsim = now, sim

    local secs = st.base
    if st.draining then
        secs = st.base - st.elapsed + (st.off or 0)
        if secs < st.floor then
            secs = st.floor
        end
    end

    local text = FormatTime(secs, st.lamp, st.short, IsEquippedItem(self.item) or (self.item ~= nil and WDC.noequip[self.item.prefab] == true), WDC.timefmt == 2)
    if text ~= self.cp_timetext then
        self.cp_timetext = text
        WDC.SetTimeText(self.percent, text)
        if #text ~= self.cp_timelen then
            LayoutTime(self, #text)
        end
    end

    -- khusus torch dan Lighter (WDC.torchlike): jadwalkan refresh berikutnya tepat saat angka detik akan berganti
    if st.draining and self.item ~= nil and WDC.torchlike[self.item.prefab] == true then
        WDC.TorchSchedule(self, secs)
    end
end

-- Torch dan Lighter: bukan detak tetap, tapi satu jadwal sekali jalan yang jatuh tepat saat angka detik berikutnya berganti
-- (teks dibulatkan ke detik terdekat). Satu refresh per detik, angka turun rata dan lebih ringan.
function WDC.TorchSchedule(self, secs)
    if self.inst == nil then
        return
    end
    if self.cp_timetask ~= nil then
        self.cp_timetask:Cancel()
        self.cp_timetask = nil
    end
    local d = secs - math.floor(secs + 0.5) + 0.52
    if d < 0.05 then
        d = 0.05
    end
    local ok, task = pcall(function()
        return self.inst:DoTaskInTime(d, function()
            self.cp_timetask = nil
            RenderTime(self)
        end)
    end)
    if ok then
        self.cp_timetask = task
    end
end

local function StartTimer(self)
    if self.cp_timetask ~= nil or self.inst == nil then
        return
    end
    local it = self.item
    if it ~= nil and WDC.torchlike[it.prefab] == true then
        return    -- jadwal torch/Lighter dibuat oleh RenderTime (WDC.TorchSchedule)
    end
    local ok, task = pcall(function()
        return self.inst:DoPeriodicTask(1, function()
            RenderTime(self)
        end)
    end)
    if ok then
        self.cp_timetask = task
    elseif not timetasklogged then
        timetasklogged = true
        print("[Item Status Display] timer hitung mundur lokal tidak tersedia, waktu hanya diperbarui saat server mengirim data")
    end
end

local function ShowTime(self, percent, maxsec, islamp, isshort)
    local item = self.item
    local st = item.cp_ts
    if st == nil then
        st = {}
        item.cp_ts = st
    end
    self.cp_ts = st

    local last = st.pct
    local changed = (last == nil) or math.abs(percent - last) > 0.0001

    if changed then
        -- pembaruan resmi dari server: sinkronkan ulang. Persen turun = sedang terpakai, naik = diisi ulang.
        local shown = (st.draining and st.base ~= nil) and (st.base - st.elapsed + (st.off or 0)) or nil
        if last ~= nil then
            st.draining = percent < last
        end
        local exact = WDC.fuelexact(item, percent)   -- persen persis dari replica fueled (bila diaktifkan)
        local edge = (exact == nil and st.draining and percent > 0) and TIME_TICK_EDGE or 0
        st.pct = percent
        st.max = maxsec
        st.lamp = islamp
        st.short = isshort
        st.base = ((exact or percent) + edge) * maxsec
        st.floor = (percent < 0.015) and 0 or math.max(0, (percent - TIME_TICK_EDGE) * maxsec)   -- 1% = rentang (0 - 1,5%): batas bawahnya 0
        st.elapsed = 0
        st.lastnow, st.lastsim = StaticNow(), GetTime()
        -- jeda antar pembaruan server = waktu 1% item ini. Hitung mundur lokal baru dihentikan setelah
        -- 1,5x jeda itu (item berumur panjang punya jeda panjang). Lampu tetap 12 detik seperti sebelumnya.
        st.stale = math.max(TIME_STALE, maxsec * 0.015 + 2)
        if shown ~= nil and st.draining and WDC.torchlike[item.prefab] == true and percent > 0 then
            local err = shown - st.base
            if math.abs(err) <= WDC.lampslewmax then
                st.off = err
            else
                st.off = 0
            end
        else
            st.off = 0
        end
        self.cp_timelen = nil -- tata letak ulang (ukuran/posisi)
    end
    -- Lampu/torch hanya terbakar saat dipakai (equip): di luar slot equip bahan bakarnya tidak berkurang,
    -- jadi hitung mundur lokal dibekukan di nilai terakhir (ditandai st.frozen).
    if st.draining and islamp and not IsEquippedItem(item) and WDC.noequip[item.prefab] ~= true then
        st.base = math.max(st.floor, st.base - st.elapsed + (st.off or 0))
        st.elapsed = 0
        st.off = 0
        st.draining = false
        st.frozen = true
    end
    -- Lampu dipasang lagi setelah dibekukan: langsung lanjutkan hitung mundur dari nilai beku, jangan menunggu
    -- persen dari server berubah (1% bisa memakan beberapa detik).
    if st.frozen and not st.draining and islamp and IsEquippedItem(item) and percent > 0 then
        st.frozen = false
        st.off = 0
        st.draining = true
        st.elapsed = 0
        st.lastnow, st.lastsim = StaticNow(), GetTime()
    end
    self.cp_timetext = nil -- paksa tulis ulang teks (_SetPercent bawaan game baru saja menulis "NN%")

    -- hitung mundur lokal per detik: lampu dan pakaian pendek selalu, item lain saat sisa waktunya <= 1 hari
    if st.draining and (islamp or isshort or st.base <= DaySeconds()) then
        StartTimer(self)
    else
        StopTimer(self)
    end
    RenderTime(self)
end
------------------------------------------------------------------
-- Widget info di atas slot equip (tangan / badan / kepala)
--
-- "Tab" kecil yang menempel di tepi atas slot, selebar slot, dengan bingkai yang sama seperti plat angka
-- bawaan game (gauge_frame dari hud_redux). Plat diambil dari aset game, dibuat abu-abu netral, lalu dipecah
-- jadi 9 bagian (images/cp_tab.tex + cp_tab.xml) dan diwarnai lewat tint tema; teks diberi bayangan.
--
-- Isi (info KEBALIKAN dari yang sudah tampil di slot):
--   Percent : angka points (alat, senjata, armor, pakaian, topi) / sisa waktu (lampu dan item berbasis waktu)
--   Points  : persen untuk semuanya (termasuk lampu)
--   Bar     : sesuai opsi Light Source (waktu/persen) dan Equipment (persen/points)
--   Item busuk (hambat, icehat, dll): kebalikan dari Spoilage Text (Percent -> waktu, Time -> persen)
-- Widget adalah anak dari ItemTile slot equip, jadi ukuran dan posisinya otomatis mengikuti hotbar.
-- Tidak ada OnUpdate. Hanya diperbarui di dalam ItemTile:SetPercent / SetPerishPercent. Tugas berkala hanya
-- jalan sebentar saat muncul (fade sekitar 0,10 detik) dan saat menampilkan waktu yang berkurang (1 detik).
------------------------------------------------------------------
local WD = {}
WD.Widget, WD.Text = nil, nil
if WDC.show ~= 0 then
    local okw, modw = pcall(require, "widgets/widget")
    local okt, modt = pcall(require, "widgets/text")
    if okw and okt then
        WD.Widget, WD.Text = modw, modt
    end
end

WD.K = {
    w = 66.6,             -- lebar tab (disesuaikan dengan kotak biru slot)
    gap = -0.6,            -- jarak tab ke tepi atas slot (0 = menempel, negatif = menimpa bingkai slot, positif = naik)
}
-- (TIDAK DIPAKAI lagi, sisa tab lama yang digambar dari gambar putih) Profil sudut atas (inset dari tepi kiri/kanan untuk baris ke-1, 2, 3 dari atas).
WD.CORNER = { 4, 2, 1 }
WD.SIZES = { { h = 23, text = 18 }, { h = 30, text = 24 }, { h = 35, text = 28 } }
WD.FILL_ALPHA = { 0.54, 0.74, 0.94 }
WD.THEMES = { { 1, 1, 1 }, { 0.45, 0.82, 0.95 }, { 0.88, 0.76, 0.45 }, { 0.92, 0.70, 1 } }  -- tint untuk plat abu-abu: 1 Grey (polos), 2 Teal, 3 Brown, 4 Purple
-- (TIDAK DIPAKAI lagi: BORDER, HILITE, FILL_TOP, FILL_BOT adalah sisa tab lama; warna plat sekarang dari cp_tab + tint tema.)
WD.BORDER = { 0.27, 0.20, 0.13 }
WD.HILITE = { 0.30, 0.23, 0.15 }
WD.FILL_TOP = { 0.22, 0.165, 0.105 }
WD.FILL_BOT = { 0.19, 0.14, 0.09 }
WD.errlogged = false

-- Slot equip item ini (string seperti "hands"), atau nil kalau tidak sedang dipakai.
function WD.EquipSlot(item)
    local replica = item ~= nil and item.replica or nil
    local eq = replica ~= nil and replica.equippable or nil
    if eq == nil or eq.IsEquipped == nil then
        return nil
    end
    local ok, equipped = pcall(eq.IsEquipped, eq)
    if not ok or equipped ~= true then
        return nil
    end
    if eq.EquipSlot ~= nil then
        local ok2, slot = pcall(eq.EquipSlot, eq)
        if ok2 and type(slot) == "string" then
            return slot
        end
    end
    return "unknown"
end

function WD.Allowed(slot)
    if WDC.show == 1 then
        return true
    end
    local ishand = (slot == EQUIPSLOTS.HANDS)
    if WDC.show == 2 then
        return ishand
    end
    return not ishand
end

-- Satu bagian plat tab (tl, tm, tr, ml, mm, mr, bl, bm, br) dari atlas images/cp_tab.xml.
local function MakeTabPart(root, name)
    local ok, img = pcall(Image, "images/cp_tab.xml", name)
    if not ok or img == nil then
        return nil
    end
    img = root:AddChild(img)
    img:SetClickable(false)
    return img
end

function WD.Ensure(self)
    if self.cp_wd ~= nil then
        return self.cp_wd
    end
    if WD.Widget == nil or WD.Text == nil then
        return nil
    end
    local K = WD.K
    local sz = WD.SIZES[WDC.size]
    local ok, wd = pcall(function()
        local root = self:AddChild(WD.Widget("cp_equipwidget"))
        root:SetClickable(false)
        root:SetPosition(0, TILE_HALF + K.gap, 0)   -- titik asal = tengah bawah tab

        local w, h = K.w, sz.h
        -- plat selebar dan setinggi tab (w x h); tebal bingkai mengikuti proporsi plat bawaan game (111 x 132 px,
        -- sudut 16 x 14 px). K.tab_dw / K.tab_dh (opsional) menambah lebar / tinggi plat.
        local pw = w + (K.tab_dw or 0)
        local ph = h + (K.tab_dh or 0)
        local cx = 16 * (w + 4) / 111
        local cy = 14 * (h + 8) / 132
        local y0 = h / 2 - ph / 2
        local xs = { -pw / 2, -pw / 2 + cx, pw / 2 - cx, pw / 2 }
        local ys = { y0, y0 + cy, y0 + ph - cy, y0 + ph }
        local rows = { "b", "m", "t" }
        local cols = { "l", "m", "r" }
        local parts = {}
        for ri = 1, 3 do
            for ci = 1, 3 do
                local img = MakeTabPart(root, rows[ri] .. cols[ci] .. ".tex")
                if img == nil then
                    root:Kill()
                    return nil
                end
                local x1, x2, y1, y2 = xs[ci], xs[ci + 1], ys[ri], ys[ri + 1]
                img:SetSize(x2 - x1, y2 - y1)
                img:SetPosition((x1 + x2) / 2, (y1 + y2) / 2, 0)
                parts[#parts + 1] = img
            end
        end

        local ty = h / 2 + 1
        local sh = root:AddChild(WD.Text(NUMBERFONT, sz.text))   -- bayangan teks
        sh:SetClickable(false)
        sh:SetPosition(1, ty - 1, 0)
        local txt = root:AddChild(WD.Text(NUMBERFONT, sz.text))
        txt:SetClickable(false)
        txt:SetPosition(0, ty, 0)
        return {
            root = root, parts = parts, txt = txt, sh = sh,
            fade = 1, shown = false,
        }
    end)
    if not ok then
        if not WD.errlogged then
            WD.errlogged = true
            print("[Item Status Display] widget equip error: " .. tostring(wd))
        end
        return nil
    end
    if wd == nil then
        WD.Retry(self)   -- gambar belum bisa dimuat: coba lagi otomatis
        return nil
    end
    self.cp_wd = wd
    return wd
end

-- Warnai semua bagian plat sesuai keadaan sekarang (tint tema, fade masuk, opsi keburaman).
function WD.Paint(wd)
    local k = wd.fade
    local a = math.min(1, WD.FILL_ALPHA[WDC.opacity] + 0.06) * k
    local th = WD.THEMES[WDC.theme]
    for i = 1, #wd.parts do
        wd.parts[i]:SetTint(th[1], th[2], th[3], a)
    end

    local r, g, b = wd.cr, wd.cg, wd.cb
    wd.txt:SetColour(r, g, b, k)
    wd.sh:SetColour(0, 0, 0, 0.8 * k)
    if wd.tl ~= nil then
        wd.tl:SetColour(r, g, b, k)
        wd.tlsh:SetColour(0, 0, 0, 0.8 * k)
    end
end

-- Awalan "~" dibuat sebagai teks terpisah (dibuat sekali, hanya kalau dibutuhkan) supaya ANGKA tetap
-- persis di tengah, sama seperti angka tanpa "~".
function WD.MakePrefix(wd)
    local sh = wd.root:AddChild(WD.Text(NUMBERFONT, wd.tsize))
    sh:SetClickable(false)
    local tl = wd.root:AddChild(WD.Text(NUMBERFONT, wd.tsize))
    tl:SetClickable(false)
    sh:SetScale(wd.s, wd.s, 1)
    tl:SetScale(wd.s, wd.s, 1)
    wd.tlsh, wd.tl = sh, tl
end

-- Isi teks (angka di tengah, awalan "~" di kirinya) dan kecilkan otomatis kalau terlalu lebar untuk tab.
function WD.Layout(wd, text, prefix)
    if text == wd.text and prefix == wd.prefix then
        return
    end
    wd.text, wd.prefix = text, prefix
    wd.txt:SetString(text)
    wd.sh:SetString(text)
    local tw = TextWidth(wd.txt) or (#text * 11)

    local pw = 0
    if prefix ~= nil then
        if wd.tl == nil then
            WD.MakePrefix(wd)
        end
        wd.tl:SetString(prefix)
        wd.tlsh:SetString(prefix)
        wd.tl:Show()
        wd.tlsh:Show()
        pw = TextWidth(wd.tl) or 10
    elseif wd.tl ~= nil then
        wd.tl:Hide()
        wd.tlsh:Hide()
    end

    -- jarak yang dibutuhkan dari tengah ke kiri = setengah angka + awalan
    local need = tw / 2 + pw
    local half = WD.K.w / 2 - 4
    local s = 1
    if need > half then
        s = math.max(0.6, half / need)
    end
    if s ~= wd.s then
        wd.s = s
        wd.txt:SetScale(s, s, 1)
        wd.sh:SetScale(s, s, 1)
        if wd.tl ~= nil then
            wd.tl:SetScale(s, s, 1)
            wd.tlsh:SetScale(s, s, 1)
        end
    end
    if prefix ~= nil then
        local x = -(tw / 2 + pw / 2) * s
        wd.tl:SetPosition(x, wd.ty, 0)
        wd.tlsh:SetPosition(x + 1, wd.ty - 1, 0)
    end
end

function WD.StopTick(wd)
    if wd.tick ~= nil then
        wd.tick:Cancel()
        wd.tick = nil
    end
end

function WD.StopFade(wd)
    if wd.fadetask ~= nil then
        wd.fadetask:Cancel()
        wd.fadetask = nil
    end
end

function WD.Hide(self)
    local wd = self.cp_wd
    if wd ~= nil then
        WD.StopTick(wd)
        WD.StopFade(wd)
        wd.shown = false
        wd.fade = 1
        wd.root:Hide()
    end
end

-- Fade masuk sekali saat tab muncul: 3 langkah x 0,033 detik (sekitar 0,10 detik), lalu tugasnya berhenti sendiri.
function WD.StartFade(self, wd)
    WD.StopFade(wd)
    wd.fade = 0.25
    local n = 0
    local ok, task = pcall(function()
        return self.inst:DoPeriodicTask(0.033, function()
            n = n + 1
            wd.fade = math.min(1, 0.25 + n * 0.25)
            WD.Paint(wd)
            if wd.fade >= 1 then
                WD.StopFade(wd)
            end
        end)
    end)
    if ok then
        wd.fadetask = task
    else
        wd.fade = 1
    end
end

-- Warna dasar + tampilkan. text = nil kalau teks diatur oleh hitung mundur.
-- prefix = awalan terpisah (mis. "~") yang tidak menggeser angka dari tengah.
function WD.Present(self, wd, text, percent, prefix)
    if WDC.colour == 1 then
        wd.cr, wd.cg, wd.cb = ColourAt(percent)
    else
        wd.cr, wd.cg, wd.cb = 1, 1, 1
    end
    if text ~= nil then
        WD.Layout(wd, text, prefix)
    end

    if not wd.shown then
        wd.shown = true
        wd.root:Show()
        WD.StartFade(self, wd)
    end
    WD.Paint(wd)
end

-- Hitung mundur sisa waktu (sama dengan logika teks waktu di slot mode Points; status disimpan di ITEM
-- supaya tidak hilang saat item dilepas dan dipakai lagi).
function WD.RenderTime(wd)
    local st = wd.ts
    if st == nil then
        return
    end
    local now, sim = StaticNow(), GetTime()
    if st.draining then
        local gap = now - (st.lastnow or now)
        if gap > st.stale then
            st.base = math.max(st.floor, st.base - st.elapsed)
            st.elapsed = 0
            st.draining = false
        else
            local dt = math.min(sim - (st.lastsim or sim), gap)
            if dt < 0 then
                dt = 0
            elseif dt > TIME_MAX_STEP then
                dt = TIME_MAX_STEP
            end
            if not IsPaused() then
                st.elapsed = st.elapsed + dt
                WDC.lampslewstep(st, dt)
            end
            if st.elapsed > st.stale then
                st.base = math.max(st.floor, st.base - st.stale)
                st.elapsed = 0
                st.draining = false
            end
        end
    end
    st.lastnow, st.lastsim = now, sim

    local secs = st.base
    if st.draining then
        secs = math.max(st.floor, st.base - st.elapsed + (st.off or 0))
    else
        WD.StopTick(wd)
    end
    WD.Layout(wd, FormatTime(secs, st.lamp, st.short, true))

    -- khusus torch dan Lighter (WDC.torchlike): jadwalkan refresh berikutnya tepat saat angka detik akan berganti
    if st.draining and wd.istorch == true then
        WD.TorchSchedule(wd, secs)
    end
end

function WD.TorchSchedule(wd, secs)
    local owner = wd.owner
    if owner == nil then
        return
    end
    WD.StopTick(wd)
    local d = secs - math.floor(secs + 0.5) + 0.52
    if d < 0.05 then
        d = 0.05
    end
    local ok, task = pcall(function()
        return owner:DoTaskInTime(d, function()
            wd.tick = nil
            WD.RenderTime(wd)
        end)
    end)
    if ok then
        wd.tick = task
    end
end

function WD.SyncTime(self, wd, percent, maxsec, islamp, isshort)
    local item = self.item
    local st = item.cp_wts
    if st == nil then
        st = {}
        item.cp_wts = st
    end
    wd.ts = st
    -- Tab muncul lagi setelah item sempat dilepas: lampu tidak terbakar di luar slot equip, jadi waktu yang hilang
    -- tidak boleh ikut dihitung.
    if st.draining and st.lamp and st.lastnow ~= nil and StaticNow() - st.lastnow > 2 then
        st.base = math.max(st.floor or 0, st.base - st.elapsed + (st.off or 0))
        st.elapsed = 0
        st.off = 0
        st.lastnow, st.lastsim = StaticNow(), GetTime()
    end

    local last = st.pct
    if last == nil or math.abs(percent - last) > 0.0001 then
        local shown = (st.draining and st.base ~= nil) and (st.base - st.elapsed + (st.off or 0)) or nil
        if last ~= nil then
            st.draining = percent < last
        end
        local exact = WDC.fuelexact(item, percent)   -- persen persis dari replica fueled (bila diaktifkan)
        local edge = (exact == nil and st.draining and percent > 0) and TIME_TICK_EDGE or 0
        st.pct = percent
        st.lamp, st.short = islamp, isshort
        st.base = ((exact or percent) + edge) * maxsec
        st.floor = (percent < 0.015) and 0 or math.max(0, (percent - TIME_TICK_EDGE) * maxsec)   -- 1% = rentang (0 - 1,5%): batas bawahnya 0
        st.elapsed = 0
        st.lastnow, st.lastsim = StaticNow(), GetTime()
        st.stale = math.max(TIME_STALE, maxsec * 0.015 + 2)
        if shown ~= nil and st.draining and WDC.torchlike[item.prefab] == true and percent > 0 then
            local err = shown - st.base
            if math.abs(err) <= WDC.lampslewmax then
                st.off = err
            else
                st.off = 0
            end
        else
            st.off = 0
        end
    end

    wd.owner = self.inst
    wd.istorch = (self.item ~= nil and WDC.torchlike[self.item.prefab] == true)
    if st.draining then
        if wd.istorch then
            -- jadwal torch/Lighter dibuat oleh WD.RenderTime (tepat saat angka detik berganti)
        elseif wd.tick == nil and self.inst ~= nil then
            local ok, task = pcall(function()
                return self.inst:DoPeriodicTask(1, function()
                    WD.RenderTime(wd)
                end)
            end)
            if ok then
                wd.tick = task
            end
        end
    else
        WD.StopTick(wd)
    end
    WD.RenderTime(wd)
end

-- Jalur durability biasa (alat, senjata, armor, pakaian, topi, lampu): dipanggil dari ItemTile:SetPercent.
function WD.Update(self, percent)
    local slot = nil
    if type(percent) == "number" and percent <= 1 then
        slot = WD.EquipSlot(self.item)
    end
    if slot == nil or not WD.Allowed(slot) then
        WD.Hide(self)
        return
    end

    local item = self.item
    local pv, approx = PointsValue(item, percent)
    local tmax, tlamp, tshort = nil, false, false
    if pv == nil then
        tmax, tlamp, tshort = TimeMax(item)
    end

    -- apa yang ditampilkan: "pct" | "points" | "time" | nil (tidak ada info tambahan)
    local kind = nil
    if displaymode == 1 then
        -- Percent: points untuk alat/senjata/armor/pakaian/topi, waktu untuk lampu dan item berbasis waktu
        if pv ~= nil then
            kind = "points"
        elseif tmax ~= nil then
            kind = "time"
        end
    elseif displaymode == 4 then
        -- Points: persen untuk semuanya (lampu juga persen, bukan waktu)
        kind = "pct"
    else
        -- Bar: sesuai opsi
        if tmax ~= nil then
            kind = (WDC.light == 1) and "time" or "pct"
        elseif WDC.gear == 2 and pv ~= nil then
            kind = "points"
        else
            kind = "pct"
        end
    end
    if kind == nil then
        WD.Hide(self)
        return
    end

    local wd = WD.Ensure(self)
    if wd == nil then
        return
    end

    if kind == "time" then
        WD.SyncTime(self, wd, percent, tmax, tlamp, tshort)
        WD.Present(self, wd, nil, percent)
    else
        WD.StopTick(wd)
        local text, prefix = nil, nil
        if kind == "points" then
            local n = math.floor(pv + 0.5)
            if pv > 0 and n < 1 then n = 1 end
            text = tostring(n)
            if approx then
                prefix = APPROX_PREFIX
            end
        else
            local pct = math.floor(percent * 100 + 0.5)
            if percent > 0 and pct < 1 then pct = 1 end
            text = pct .. "%"
        end
        WD.Present(self, wd, text, percent, prefix)
    end
end

function WD.SafeUpdate(self, percent)
    local ok, err = pcall(WD.Update, self, percent)
    if not ok and not WD.errlogged then
        WD.errlogged = true
        print("[Item Status Display] widget equip error: " .. tostring(err))
    end
end

-- Status equip dari server bisa baru sinkron sesaat setelah tile dibuat: cek ulang satu kali per tile.
function WD.Recheck(self)
    if self.cp_wdrecheck ~= nil or self.inst == nil then
        return
    end
    local replica = self.item ~= nil and self.item.replica or nil
    if replica == nil or replica.equippable == nil then
        return
    end
    self.cp_wdrecheck = true
    pcall(function()
        self.inst:DoTaskInTime(0.3, function()
            if self.cp_lastpct ~= nil then
                WD.SafeUpdate(self, self.cp_lastpct)
            end
            if self.cp_lastperish ~= nil and WD.SafeUpdateSpoil ~= nil then
                WD.SafeUpdateSpoil(self, self.cp_lastperish)
            end
        end)
    end)
end
function ItemTile:SetPercent(percent, ...)
    _SetPercent(self, percent, ...)

    -- Persen bulat seperti yang tampil di teks. Item yang belum rusak sama sekali = 100.
    local pct = nil
    if percent ~= nil then
        pct = math.floor(percent * 100 + 0.5)
        if percent > 0 and pct < 1 then pct = 1 end
    end
    local full = (pct == 100)

    -- Bar (hanya di mode Bar). Di 100% bar tidak ditampilkan dan belum dibuat.
    local barmode = false
    if displaymode == 2 and percent ~= nil and percent <= 1 and not barfailed then
        barmode = true
        if full and WDC.hidefull == 1 then
            HideBar(self)
        elseif EnsureBar(self) then
            local len, t = BarFill(percent)
            local r, g, b = ColourAt(t)
            ShowBar(self, len, r, g, b)
        else
            barmode = false -- gambar gagal dimuat: kembali menampilkan teks
        end
    else
        HideBar(self)
    end

    -- Teks persen / angka durability
    if self.percent ~= nil then
        local pointsvalue, approx = nil, false
        local timemax, timelamp, timeshort = nil, false, false
        if displaymode == 4 and percent ~= nil then
            if not pointslogged then
                pointslogged = true
                WDC.ilog("[Item Status Display] mode Points: server satu proses dengan klien = "
                    .. tostring(TheWorld ~= nil and TheWorld.ismastersim == true))
            end
            pointsvalue, approx = PointsValue(self.item, percent)
            if pointsvalue == nil and percent <= 1 then
                -- bukan alat/armor berpoin: coba tampilkan sisa waktu (lampu, payung, topi, dll)
                timemax, timelamp, timeshort = TimeMax(self.item)
            end
        end

        if pointsvalue ~= nil then
            StopTimer(self)
            ShowPoints(self, pointsvalue, approx)
        elseif timemax ~= nil then
            ShowTime(self, percent, timemax, timelamp, timeshort)
        else
            StopTimer(self)
            RestoreText(self)
            -- Hanya diubah kalau bukan ukuran default (level 5), supaya perilaku asli game tidak tersentuh.
            if math.abs(textscale - 1) > 0.001 then
                self.percent:SetScale(textscale, textscale, 1)
            end
        end

        -- Warna (Percent dan Points): mengikuti palet yang sama dengan bar. <= 1 supaya kompatibel
        -- dengan mod lain (mis. UM) yang membuat durability melebihi 100%.
        if percent ~= nil and percent <= 1 then
            local r, g, b = ColourAt(percent)
            self.percent:SetColour({ r, g, b, 1 })
            self.percent.cp_col = { r, g, b }
            if self.percent.cp_plus ~= nil then
                self.percent.cp_plus:SetColour(r, g, b, 1)
            end
        end

        -- -- Mode Bar: teks selalu disembunyikan. Mode lain: disembunyikan di 100% bila HideFull = 1.
        local hidetext = barmode or (WDC.hidefull == 1 and full and percent ~= nil and percent <= 1)
        if hidetext then
            self.percent:Hide()
        elseif self.cp_fullhid then
            self.percent:Show()
        end
        self.cp_fullhid = hidetext
    end

    -- Simpan persen terakhir (dipakai untuk mencoba ulang bila gambar belum bisa dimuat)
    self.cp_lastpct = percent
    if displaymode == 2 and barfailed then
        WD.Retry(self)
    end

    -- Widget info di atas slot equip (hanya item yang sedang dipakai)
    if WDC.show ~= 0 then
        WD.SafeUpdate(self, percent)
        WD.Recheck(self)
    end
end
-- Soul Jar: finiteuses di sini bukan durability, hanya penanda seberapa penuh toples (persen x 40 = jumlah jiwa).
-- Hanya di mode Points: tampil jumlah jiwa dan tidak ikut sembunyi di 100% (penuh = 40). Mode lain tampil normal.
do
    local _SetPercentMain = ItemTile.SetPercent
    function ItemTile:SetPercent(percent, ...)
        local it = self.item
        if it ~= nil and it.prefab == "wortox_souljar" then
            local hf = WDC.hidefull
            WDC.hidefull = 0
            local ok, err = pcall(_SetPercentMain, self, percent, ...)
            WDC.hidefull = hf
            if not ok and not WDC.soulerrlogged then
                WDC.soulerrlogged = true
                print("[Item Status Display] soul jar error: " .. tostring(err))
            end
            return
        end
        return _SetPercentMain(self, percent, ...)
    end
end
------------------------------------------------------------------
-- Bookstation (rak buku Wickerbottom)
-- Buku di dalam rak mengikuti mode durability yang dipilih di menu. Percent dan Points memakai ukuran dan tata
-- letak tetap (tidak ikut Percent Text Size atau Points Text Size); Bar sepenuhnya mengikuti pengaturan bar:
--   * Percent : teks persen di pojok kanan atas, ukuran level 2
--   * Bar     : bar mengikuti Bar Position dan Bar Thickness di menu (tidak diubah)
--   * Points  : "sekarang/maksimum" (mis. 4/5) di pojok kanan atas, ukuran level 3
--   * Hitung mundur sampai penuh : tengah bawah ikon (opsi "Bookcase Timer": Off / Min:Sec / Days)
-- Aturan game (tuning.lua / bookstation.lua): tiap BOOKSTATION_RESTORE_TIME (30 detik) tiap buku mendapat
-- BOOKSTATION_RESTORE_AMOUNT (1% dari maksimum), dua kali lipat (BOOKSTATION_WICKER_BONUS) bila ada pemain bertag
-- "bookbuilder" (Wickerbottom) dalam BOOKSTATION_BONUS_RANGE (12 unit).
-- Waktu tick server tidak dikirim ke client. Saat persen buku naik (satu tick), waktunya dicatat di rak, lalu tick
-- berikutnya = catatan + 30 detik. Sebelum ada tick yang teramati, tick berikutnya dianggap 30 detik lagi.
-- Murni sisi client dan hanya MEMBACA. Timer 1 detik hanya hidup di tile buku yang ada di dalam rak.
------------------------------------------------------------------
do
    local Text = require("widgets/text")
    local BK_PCT_SCALE = 0.7                            -- teks persen: level 2 (level * 0.1 + 0.5)
    local BK_PTS_SCALE = (0.3 + 3 * 0.1) * POINTS_BOOST -- angka points: level 3
    local BK_TIME_SCALE = 0.7                           -- hitung mundur (Thermal Stone memakai 0.85)
    local BK_PAD = 2                                    -- jarak teks dari pojok slot
    local BK_TXT_H = 30                                 -- tinggi baku teks untuk menempel ke pojok atas (persen dan points sama)
    local BK_PCT_MAXW = 45                              -- lebar maksimum teks persen; "100%" diperkecil agar muat
    local BK_PCT_PAD = -3                               -- khusus persen: lebar area teks lebih besar dari hurufnya, geser ke kanan
    local BK_TIMER = GMCD("BookstationTimer")           -- 0 = mati, 1 = m:ss (awal), 2 = hari
    if BK_TIMER ~= 0 and BK_TIMER ~= 2 then
        BK_TIMER = 1
    end

    local function BkTun(name, default)
        local v = TUNING ~= nil and TUNING[name] or nil
        if type(v) == "number" and v > 0 then
            return v
        end
        return default
    end

    -- Rak tempat tile ini berada (nil bila bukan di bookstation).
    local function BkStation(self)
        local item = self.item
        if item == nil or type(item.prefab) ~= "string" then
            return nil
        end
        local holder = WDC.holder(self, item)
        if holder ~= nil and holder.prefab == "bookstation" then
            return holder
        end
        return nil
    end

    -- Pengali pemulihan: 2 bila ada Wickerbottom (hidup) dalam jangkauan rak, selain itu 1.
    local function BkBonus(station)
        local mult = BkTun("BOOKSTATION_WICKER_BONUS", 2)
        local range = BkTun("BOOKSTATION_BONUS_RANGE", 12)
        local x, _, z = station.Transform:GetWorldPosition()
        local r2 = range * range
        for _, p in ipairs(AllPlayers) do
            if p:HasTag("bookbuilder") and not p:HasTag("playerghost") then
                local px, _, pz = p.Transform:GetWorldPosition()
                local dx, dz = px - x, pz - z
                if dx * dx + dz * dz <= r2 then
                    return mult
                end
            end
        end
        return 1
    end

    -- Durability sekarang dan maksimum (angka pecahan). Host: dibaca dari komponen. Client: persen persis dari server
    -- (bila ada) atau persen game x maksimum.
    local function BkValues(self, percent)
        local item = self.item
        local max = FindMaxPoints(item.prefab)
        local fu = item.components ~= nil and item.components.finiteuses or nil
        if fu ~= nil and type(fu.total) == "number" and fu.total > 0 then
            max = fu.total
        end
        if max == nil or max <= 0 then
            return nil
        end
        local cur = nil
        local approx = false
        if fu ~= nil and type(fu.current) == "number" then
            cur = fu.current
        else
            local ex = WDC.exact(item)
            if ex ~= nil and math.abs(ex - percent) > 0.0075 then
                ex = nil
            end
            approx = (ex == nil)                        -- hanya dari persen game (dibulatkan ke 1%)
            cur = (ex or percent) * max
        end
        if approx then
            -- Persen game dibulatkan ke 1%, tapi tiap tick pemulihan menambah PERSIS 1% (atau 2%) dari maksimum, dan buku
            -- yang baru dimasukkan hampir selalu punya pemakaian bulat. Jadi nilai persisnya dilacak sendiri:
            --   * pertama terlihat: kalau dekat bilangan bulat (dalam pembulatan), anggap bulat. 1/3 = 33.33% terkirim 33%.
            --   * persen naik: tambah persis selisihnya x maksimum. Persen turun (dipakai): ukur ulang.
            --   * bila melenceng lebih dari 0.6% dari persen game: ukur ulang.
            --   * persen game 100: anggap penuh (langkah terakhir bisa terlihat paling cepat setengah tick lebih awal).
            -- Disimpan di item supaya tetap ada saat rak ditutup dan dibuka lagi.
            local tol = 0.006 * max
            local x, xp = item.cp_bkx, item.cp_bkxp
            if x == nil or percent < xp - 0.0001 then
                local k = math.floor(cur + 0.5)
                if math.abs(cur - k) <= tol then
                    x = k
                else
                    x = cur
                end
            elseif percent > xp + 0.0001 then
                x = x + (percent - xp) * max
            end
            if math.abs(x - cur) > tol then
                x = cur
            end
            if percent >= 0.995 then
                x = max                                 -- tick terakhir tidak mengubah persen game (99.67% dan 100% sama-sama 100): anggap penuh
            end
            item.cp_bkx, item.cp_bkxp = x, percent
            cur = x
        end
        if cur < 0 then
            cur = 0
        elseif cur > max then
            cur = max
        end
        return cur, max, approx
    end

    -- Sisa detik sampai penuh, atau nil bila sudah penuh. "born" = kapan tile buku ini dibuat.
    local function BkRemaining(station, cur, max, born)
        local deficit = 1 - cur / max
        if deficit <= 0.0005 then
            return nil
        end
        local per = BkTun("BOOKSTATION_RESTORE_TIME", 30)
        local bonus = BkBonus(station)
        local step = BkTun("BOOKSTATION_RESTORE_AMOUNT", 0.01) * bonus
        local n = math.ceil(deficit / step - 0.000001)
        if n < 1 then
            n = 1
        end
        local nxt = per
        local last = station.cp_bktick
        if last ~= nil then
            -- Tick server terjadi tiap "per" detik dari tick terakhir yang teramati, walau tidak semuanya terlihat
            -- (mis. buku sedang di luar rak).
            local tot = GetTime() - last
            local k = math.floor(tot / per)
            local el = tot - k * per
            if k >= 1 and el < 1.5 and born <= last + k * per then
                nxt = 0                                 -- tick sudah waktunya tapi belum terlihat (jeda jaringan): tunggu
            else
                nxt = per - el
            end
        end
        return nxt + (n - 1) * per, bonus
    end

    -- Opsi 1: m:ss, tapi di bawah 1 menit tampil detik saja (mis. 59s). Opsi 2: di atas 1 hari game (8 menit) hari
    -- desimal (mis. 1.3d), selebihnya sama dengan opsi 1.
    local function BkFormat(sec)
        if BK_TIMER == 2 then
            local day = DaySeconds()
            if sec > day + 0.001 then
                local t = math.ceil(sec / day * 10 - 0.001)
                if t < 11 then
                    t = 11
                end
                if t % 10 == 0 then
                    return string.format("%dd", math.floor(t / 10))
                end
                return string.format("%d.%dd", math.floor(t / 10), t % 10)
            end
        end
        local s = math.ceil(sec - 0.001)
        if s < 1 then
            s = 1
        end
        if s < 60 then
            return string.format("%ds", s)
        end
        return string.format("%d:%02d", math.floor(s / 60), s % 60)
    end

    local function BkSize(t)
        local ok, w, h = pcall(t.GetRegionSize, t)
        if ok and type(w) == "number" and w > 0 then
            return w, (type(h) == "number" and h > 0) and h or nil
        end
        return nil, nil
    end

    local function BkSlot(self)
        local w, h = 64, 64
        if self.image ~= nil and self.image.GetSize ~= nil then
            local ok, pw, ph = pcall(self.image.GetSize, self.image)
            if ok and type(pw) == "number" and pw > 0 and type(ph) == "number" and ph > 0 then
                w, h = pw, ph
            end
        end
        return w, h
    end

    -- Teks di pojok kanan atas slot (sama dengan angka durability Thermal Stone / Thermic tools).
    local function BkCorner(self, t, s, padx)
        local w = BkSize(t)
        w = (w or 24) * s
        local h = BK_TXT_H * s
        local sw, sh = BkSlot(self)
        t:SetPosition(sw / 2 - (padx or BK_PAD) - w / 2, sh / 2 - BK_PAD - h / 2, 0)
    end

    local function BkEnsure(self)
        if self.cp_bk ~= nil then
            return self.cp_bk
        end
        local ok, tx = pcall(function()
            local t = self:AddChild(Text(NUMBERFONT, 42))
            t:SetClickable(false)
            t:SetColour(1, 1, 1, 1)
            t:Hide()
            return t
        end)
        self.cp_bk = ok and { txt = tx } or false
        return self.cp_bk
    end


    -- Timer buku: putih = waktu x1 (selalu). Saat Wickerbottom dekat (x2) dan angka sudah berjalan, teks emas (waktu
    -- dengan bonus, plus segitiga kecil) dan putih bergantian di tempat yang sama dengan crossfade (tanpa jeda kosong).
    -- Teks putih dan emas SELALU memakai rumus posisi dan ukuran yang sama persis (baik x1 maupun x2), jadi tidak ada
    -- geseran saat Wickerbottom terdeteksi. Letak segitiga: di kanan angka (angka digeser ke kiri secukupnya bila
    -- tidak muat), kecuali bar kiri atau kanan: angka tidak digeser sama sekali dan segitiga tepat di atas angka.
    -- Siklus mulai dari emas penuh tiap sesi x2 baru: emas 8s -> crossfade -> putih 5.5s -> crossfade -> ulang.
    -- Selama menunggu tick pertama (angka masih diam), tidak ada animasi: putih x1 tampil diam.
    local BK_GOLD = { 1, 0.92, 0.35 }                   -- warna teks x2 dan segitiganya
    local BK_T_GOLD = 8.0                               -- lama emas tampil penuh
    local BK_T_WHITE = 5.5                              -- lama putih tampil penuh
    local BK_T_IN = 1.6                                 -- lama fade in (teks yang masuk)
    local BK_T_OUT = 0.7                                -- lama fade out (teks yang keluar)
    local BK_FADE_DT = 0.066                            -- jeda pembaruan saat x2 aktif (sekitar 15 kali per detik)
    local BK_TRI = "\226\150\178"                       -- karakter ▲ (U+25B2) dalam byte UTF-8
    local BK_TRI_SIZE = 16                              -- ukuran font segitiga
    local BK_TRI_W = 8                                  -- lebar tampilan segitiga (tetap, tidak diukur)
    local BK_TRI_GAP = 2                                -- jarak segitiga dari angka emas (mode segitiga di kanan)
    local BK_TRI_UP = 19                                -- jarak segitiga di atas angka (mode bar kiri / kanan)

    -- Ketebalan bar di bookstation selalu "Normal", tidak ikut pengaturan Bar Thickness (dipaksa saat SetPercent).
    local BK_TT = THICKNESS[2].track
    local BK_TF = THICKNESS[2].fill
    local BK_TH = math.max(1, math.floor(BK_TF * 0.4))
    local BK_CX, BK_CY = 0, 0
    if position == 1 then
        BK_CY = -TILE_HALF + MARGIN + FRAME + BK_TT / 2
    elseif position == 4 then
        BK_CY = TILE_HALF - MARGIN - FRAME - BK_TT / 2
    elseif position == 2 then
        BK_CX = TILE_HALF - MARGIN - FRAME - BK_TT / 2
    else
        BK_CX = -(TILE_HALF - MARGIN - FRAME - BK_TT / 2)
    end

    -- Titik pusat teks timer: tengah bawah ikon (posisi sama dengan teks waktu Thermal Stone). Hanya bar bawah yang
    -- menaikkan teks (setinggi bar). Bar kiri, kanan, dan atas: tidak digeser.
    local function BkOrigin()
        local dy = 0
        if displaymode == 2 and position == 1 then
            dy = BK_TT + 2 * FRAME + 1
        end
        return 42 * 0.09 * BK_TIME_SCALE, -19 + dy
    end

    -- Bar kiri / kanan: segitiga ditaruh tepat di atas angka.
    local function BkTriAbove()
        return displaymode == 2 and (position == 2 or position == 3)
    end

    -- Bar kiri / kanan: teks digeser menjauhi bar sejauh angka TETAP (sama untuk semua panjang teks, tanpa
    -- pengecilan), jadi tidak ada gerakan saat teks berganti. Angkanya dipilih supaya teks 5 karakter (mis. 12:00)
    -- berada di tengah ruang antara bar dan tepi slot. Titik pusat dasar sudah sekitar 2.6 di kanan tengah slot,
    -- itu sebabnya geseran kiri dan kanan tidak sama besar.
    local BK_SHIFT_L = 4.5                              -- bar kiri: geser ke kanan
    local BK_SHIFT_R = 9.5                              -- bar kanan: geser ke kiri

    -- Posisi teks putih (dan emas, lewat BkPlaceGold). Rumus ini dipakai SAMA untuk x1 dan x2, jadi tidak ada geseran
    -- saat bonus mulai. Segitiga di kanan angka: angka digeser ke kiri secukupnya supaya segitiga masih di dalam slot.
    -- Bar kiri / kanan: geseran tetap (lihat BK_SHIFT_L dan BK_SHIFT_R). Mengembalikan x, y, skala.
    local function BkPlace(self, bk, str)
        local x, y = BkOrigin()
        local w = BkSize(bk.txt) or (#str * 21)
        local s = math.min(BK_TIME_SCALE, 62 / w)
        if BkTriAbove() then
            if position == 3 then
                x = x + BK_SHIFT_L
            else
                x = x - BK_SHIFT_R
            end
        else
            local sw = BkSlot(self)
            local shift = x + w * s / 2 + BK_TRI_GAP + BK_TRI_W - (sw / 2 - 1)
            if shift > 0 then
                x = x - shift
            end
        end
        bk.txt:SetScale(s, s, 1)
        bk.txt:SetPosition(x, y, 0)
        return x, y, s
    end

    -- Teks emas di titik yang persis sama dengan teks putih, dan segitiga (di kanan atau di atas angka emas).
    local function BkPlaceGold(self, bk, str)
        local g, tr = bk.gold, bk.gtri
        local px, py, s = BkPlace(self, bk, str)
        g:SetScale(s, s, 1)
        g:SetPosition(px, py, 0)
        if tr then
            if BkTriAbove() then
                tr:SetPosition(px, py + BK_TRI_UP, 0)
            else
                local wg = BkSize(g) or (#(bk.gstr or "") * 21)
                tr:SetPosition(px + wg * s / 2 + BK_TRI_GAP + BK_TRI_W / 2, py, 0)
            end
        end
    end

    -- Teks emas + segitiga (dibuat sekali, hanya saat x2 pertama kali aktif di tile ini). false bila gagal.
    local function BkGold(self, bk)
        if bk.gold ~= nil then
            return bk.gold
        end
        local ok, g = pcall(function()
            local t = self:AddChild(Text(NUMBERFONT, 42))
            t:SetClickable(false)
            t:SetColour(BK_GOLD[1], BK_GOLD[2], BK_GOLD[3], 0)
            t:Hide()
            return t
        end)
        bk.gold = ok and g or false
        if bk.gold then
            local ok2, tr = pcall(function()
                local t = self:AddChild(Text(NUMBERFONT, BK_TRI_SIZE))
                t:SetClickable(false)
                t:SetString(BK_TRI)
                t:SetColour(BK_GOLD[1], BK_GOLD[2], BK_GOLD[3], 0)
                t:Hide()
                return t
            end)
            bk.gtri = ok2 and tr or false
        end
        return bk.gold
    end

    -- Waktu x1 dari waktu sekarang (rem, dengan pengali bonus): selisih jumlah tick pemulihan x 30 detik.
    local function BkRemainingX1(rem, bonus, cur, max)
        if bonus <= 1 then
            return rem
        end
        local deficit = 1 - cur / max
        local base = BkTun("BOOKSTATION_RESTORE_AMOUNT", 0.01)
        local per = BkTun("BOOKSTATION_RESTORE_TIME", 30)
        local n1 = math.ceil(deficit / base - 0.000001)
        local n2 = math.ceil(deficit / (base * bonus) - 0.000001)
        if n1 < 1 then
            n1 = 1
        end
        if n2 < 1 then
            n2 = 1
        end
        return rem + (n1 - n2) * per
    end

    local function BkEase(p)
        if p <= 0 then
            return 0
        elseif p >= 1 then
            return 1
        end
        return p * p * (3 - 2 * p)                      -- halus di awal dan akhir
    end

    -- Transparansi (putih, emas) pada saat ini, dari jam ritme milik rak. Crossfade: yang keluar memudar selama
    -- BK_T_OUT, yang masuk selama BK_T_IN, mulai bersamaan (tidak pernah kosong).
    local function BkAlphas(station)
        local cyc = BK_T_GOLD + BK_T_WHITE + 2 * BK_T_IN
        local t = (GetTime() - (station.cp_bkr0 or GetTime())) % cyc
        if t < BK_T_GOLD then
            return 0, 1
        end
        t = t - BK_T_GOLD
        if t < BK_T_IN then
            return BkEase(t / BK_T_IN), 1 - BkEase(t / BK_T_OUT)    -- emas keluar, putih masuk
        end
        t = t - BK_T_IN
        if t < BK_T_WHITE then
            return 1, 0
        end
        t = t - BK_T_WHITE
        return 1 - BkEase(t / BK_T_OUT), BkEase(t / BK_T_IN)        -- putih keluar, emas masuk
    end

    local function BkAlphaApply(bk, aw, ag)
        aw = math.floor(aw * 20 + 0.5) / 20
        ag = math.floor(ag * 20 + 0.5) / 20
        if aw ~= bk.aw then
            bk.aw = aw
            bk.txt:SetColour(1, 1, 1, aw)
        end
        if ag ~= bk.ag and bk.gold then
            bk.ag = ag
            bk.gold:SetColour(BK_GOLD[1], BK_GOLD[2], BK_GOLD[3], ag)
            if bk.gtri then
                bk.gtri:SetColour(BK_GOLD[1], BK_GOLD[2], BK_GOLD[3], ag)
            end
        end
    end

    local function BkFadeTick(self)
        local bk = self.cp_bk
        local st = bk and bk.station
        if not (bk and bk.x2 and bk.gold and st and st:IsValid()) then
            return
        end
        local aw, ag = BkAlphas(st)
        BkAlphaApply(bk, aw, ag)
    end

    -- Matikan mode x2 di tile ini: hentikan tugas pemudaran, sembunyikan emas dan segitiga, putih kembali penuh.
    -- Posisi putih tidak berubah (rumusnya sama dengan saat x2).
    local function BkX2Off(bk)
        if bk.x2 then
            bk.x2 = false
            if bk.fadetask ~= nil then
                bk.fadetask:Cancel()
                bk.fadetask = nil
            end
            if bk.gold then
                bk.gold:Hide()
            end
            if bk.gtri then
                bk.gtri:Hide()
            end
            bk.gstr, bk.lstr = nil, nil
            bk.aw, bk.ag = nil, nil
            bk.txt:SetColour(1, 1, 1, 1)
        end
    end

    local function BkX2On(self, bk, station, rem)
        local g = BkGold(self, bk)
        if not g then
            return
        end
        -- Sesi x2 = pengamatan x2 yang tidak terputus. Terputus lebih dari 2.5 detik (rak ditutup, Wickerbottom pergi,
        -- atau masa diam menunggu tick pertama) berarti sesi baru: ritme mulai lagi dari emas penuh. Jam ritme dipakai
        -- bersama semua buku di rak.
        local now = GetTime()
        if station.cp_bkx2seen == nil or now - station.cp_bkx2seen > 2.5 then
            station.cp_bkr0 = now
        end
        station.cp_bkx2seen = now
        local gs = BkFormat(rem)
        if gs ~= bk.gstr or bk.str ~= bk.lstr then
            bk.gstr, bk.lstr = gs, bk.str
            g:SetString(gs)
            BkPlaceGold(self, bk, bk.str or gs)
        end
        bk.station = station
        if not bk.x2 then
            bk.x2 = true
            g:Show()
            if bk.gtri then
                bk.gtri:Show()
            end
            local aw, ag = BkAlphas(station)
            BkAlphaApply(bk, aw, ag)
            if self.inst ~= nil then
                bk.fadetask = self.inst:DoPeriodicTask(BK_FADE_DT, function()
                    pcall(BkFadeTick, self)
                end)
            end
        end
    end

    local function BkCountdown(self, station, cur, max)
        local bk = BkEnsure(self)
        if not bk then
            return
        end
        local rem, bonus = nil, nil
        if BK_TIMER ~= 0 then
            rem, bonus = BkRemaining(station, cur, max, self.cp_bkborn or GetTime())
        end
        if rem == nil then
            BkX2Off(bk)
            if bk.shown then
                bk.shown = false
                bk.str = nil
                bk.txt:Hide()
            end
            return
        end
        local str = BkFormat(BkRemainingX1(rem, bonus, cur, max))
        -- Animasi x2 hanya bila bonus aktif DAN tick pertama sudah teramati (angka sudah berjalan).
        local x2 = bonus > 1 and station.cp_bktick ~= nil
        if str ~= bk.str then
            bk.str = str
            bk.txt:SetString(str)
            if not (x2 and bk.x2) then
                BkPlace(self, bk, str)                  -- selama x2, posisi putih diatur bersama emas (BkPlaceGold)
            end
        end
        if not bk.shown then
            bk.shown = true
            bk.txt:Show()
        end
        if x2 then
            BkX2On(self, bk, station, rem)
        else
            BkX2Off(bk)
        end
    end

    local function BkStop(self)
        local bk = self.cp_bk
        if bk then
            BkX2Off(bk)
            if bk.shown then
                bk.shown = false
                bk.str = nil
                bk.txt:Hide()
            end
        end
        if self.cp_bktask ~= nil then
            self.cp_bktask:Cancel()
            self.cp_bktask = nil
        end
        self.cp_bkprev = nil
        self.cp_bkborn = nil
        self.cp_bkon = nil
    end

    local function BkTick(self)
        local station = BkStation(self)
        local pct = self.cp_bkpct
        if station == nil or pct == nil then
            BkStop(self)
            return
        end
        local cur, max = self.cp_bkcur, self.cp_bkmax
        if cur ~= nil then
            BkCountdown(self, station, cur, max)
        end
    end

    -- Jumlah buku di rak (dari replika container di client).
    local function BkBooks(station)
        local n = 0
        local c = station.replica ~= nil and station.replica.container or nil
        if c ~= nil then
            local ok, num = pcall(c.GetNumSlots, c)
            if ok and type(num) == "number" then
                for i = 1, num do
                    local ok2, it = pcall(c.GetItemInSlot, c, i)
                    if ok2 and it ~= nil then
                        n = n + 1
                    end
                end
            end
        end
        return n
    end

    -- Di game, tugas pemulihan adalah SATU tugas milik rak (tiap 30 detik): dibatalkan saat rak tidak punya buku
    -- dan dimulai ulang (tick pertama 30 detik kemudian) saat buku pertama masuk. Buku yang keluar tidak membawa
    -- "progres" sendiri. Dua kejadian itu dicatat sebagai patokan fase.
    local function BkWatch(station)
        if station.cp_bkwatch ~= nil then
            return
        end
        station.cp_bkwatch = GetTime()
        station:ListenForEvent("itemget", function(inst)
            if GetTime() - inst.cp_bkwatch < 2 then
                return                                  -- sinkronisasi isi rak saat dibuka, bukan buku baru
            end
            if BkBooks(inst) == 1 then
                inst.cp_bktick = GetTime()
            end
        end)
        station:ListenForEvent("itemlose", function(inst)
            if GetTime() - inst.cp_bkwatch < 2 then
                return
            end
            if BkBooks(inst) == 0 then
                inst.cp_bktick = nil
            end
        end)
    end

    -- Dipanggil SESUDAH SetPercent standar (yang sudah menggambar persen / bar / points menurut mode).
    local function BkApply(self, station, percent)
        local cur, max, approx = BkValues(self, percent)
        if cur == nil then
            return
        end
        BkWatch(station)
        if self.cp_bkborn == nil then
            self.cp_bkborn = GetTime()
        end
        -- satu tick pemulihan teramati: persen naik. Waktunya jadi patokan tick berikutnya.
        local prev = self.cp_bkprev
        if prev ~= nil and percent > prev + 0.0001 then
            station.cp_bktick = GetTime()
        end
        self.cp_bkprev = percent
        self.cp_bkpct = percent
        self.cp_bkcur, self.cp_bkmax = cur, max
        self.cp_bkon = true

        local t = self.percent
        if t ~= nil then
            if displaymode == 4 then
                -- Points: "sekarang/maksimum" (dibulatkan ke bawah) di pojok kanan atas
                local shown = math.floor(cur + 0.0001)
                if shown > max then
                    shown = math.floor(max)
                end
                if t.cp_plus ~= nil then
                    t.cp_plus:Hide()
                end
                t:SetString(shown .. "/" .. math.floor(max + 0.0001))
                t:SetScale(BK_PTS_SCALE, BK_PTS_SCALE, 1)
                local r, g, b = ColourAt(percent)
                t:SetColour({ r, g, b, 1 })
                t.cp_col = { r, g, b }
                t:Show()
                self.cp_points = true
                BkCorner(self, t, BK_PTS_SCALE)
            elseif displaymode == 1 and t.shown then
                -- Percent: teks persen standar, dipindah ke pojok kanan atas
                local sc = t:GetScale()
                local s = (sc ~= nil and sc.x) or BK_PCT_SCALE
                local w = BkSize(t)
                if w ~= nil and w * s > BK_PCT_MAXW then
                    s = BK_PCT_MAXW / w
                    t:SetScale(s, s, 1)
                end
                BkCorner(self, t, s, BK_PCT_PAD)
            end
        end

        BkCountdown(self, station, cur, max)
        if BK_TIMER ~= 0 and self.cp_bktask == nil and self.inst ~= nil then
            self.cp_bktask = self.inst:DoPeriodicTask(1, function()
                local ok = pcall(BkTick, self)
                if not ok then
                    BkStop(self)
                end
            end)
        end
        if not WDC.bklogged then
            WDC.bklogged = true
            WDC.ilog("[Item Status Display] bookstation aktif: " .. tostring(self.item.prefab) .. " " .. string.format("%.2f", cur) .. "/" .. tostring(max))
        end
    end

    local _SetPercentBk = ItemTile.SetPercent
    function ItemTile:SetPercent(percent, ...)
        local station = nil
        if type(percent) == "number" and percent <= 1 then
            local ok, st = pcall(BkStation, self)
            if ok then
                station = st
            end
        end
        if station == nil then
            _SetPercentBk(self, percent, ...)
            if self.cp_bkon then
                BkStop(self)
            end
            return
        end
        -- Teks persen memakai ukuran tetap: pengaturan ukuran dipaksa hanya selama pemanggilan ini.
        local ts = textscale
        textscale = BK_PCT_SCALE
        local ok, err = pcall(_SetPercentBk, self, percent, ...)
        textscale = ts
        if not ok and not WDC.bksetperrlogged then
            WDC.bksetperrlogged = true
            print("[Item Status Display] bookstation: SetPercent error: " .. tostring(err))
        end
        local ok2, err2 = pcall(BkApply, self, station, percent)
        if not ok2 and not WDC.bkerr then
            WDC.bkerr = true
            print("[Item Status Display] bookstation error: " .. tostring(err2))
        end
    end
end
-- Bookstation: tile yang baru dibuat (mis. saat rak dibuka lagi) belum punya slot induk saat SetPercent pertama
-- dipanggil, jadi belum bisa dikenali sebagai buku di rak. Dicek ulang tepat setelah tile dipasang ke slot.
do
    local okslot, InvSlotCls = pcall(require, "widgets/invslot")
    if okslot and type(InvSlotCls) == "table" and InvSlotCls.SetTile ~= nil then
        local _SetTileBk = InvSlotCls.SetTile
        function InvSlotCls:SetTile(tile, ...)
            local r1, r2 = _SetTileBk(self, tile, ...)
            if tile ~= nil and tile.parent ~= nil and tile.item ~= nil and tile.cp_lastpct ~= nil then
                local holder = WDC.holder(tile, tile.item)
                local instation = holder ~= nil and holder.prefab == "bookstation"
                if instation ~= (tile.cp_bkon == true) then
                    pcall(tile.SetPercent, tile, tile.cp_lastpct)
                end
            end
            return r1, r2
        end
    end
end

------------------------------------------------------------------
-- Warna kebusukan makanan
--
-- Warna diisi DI BELAKANG ikon (ikon tetap tajam). Murni sisi klien, hanya MEMBACA persen dan tag.
--   * Hook: ItemTile:SetPerishPercent. Makanan = ItemTile:HasSpoilage() (sama dengan meter bawaan).
--   * Wilayah ditentukan TAG game (berganti tepat di 50% dan 20%): fresh 100-50%, stale 50-20%,
--     spoiled 20-0%. Persen dari game dibulatkan ke 1/62 di client, jadi persen DIKOREKSI tag
--     sebelum dipakai untuk warna, level, angka persen dan waktu.
--   * Tema = daftar segmen warna per wilayah. Colour Gradient On: segmen dicampur mulus; Off: satu warna rata per wilayah.
--   * Spoilage Style Display (menu): 1 = Full Slot, 2 = Meter (menyusut, permukaan bergradasi), 3 = Frame (bingkai bergradasi, tergambar di atas bingkai basah).
--   * Teks pojok kanan bawah: Off, Percent, atau Time (Simple 24d, 9.9d, 7m / Detailed 24.4d, 7m20s; tak ada data waktu = persen).
--     Ukuran dan warna teks bisa diatur (Spoil Text Size, Spoil Text Color).
--   * Meter hijau bawaan disembunyikan selama fitur aktif. Widget dibuat lazy per tile,
--     digambar ulang hanya saat persen berubah. Tanpa OnUpdate/task baru.
--   * Semua dibungkus pcall: kalau ada yang beda di versi game, fitur berhenti, game tidak crash.
------------------------------------------------------------------
local spoil_on = true -- nilai akhir ditentukan di bawah dari opsi SpoilStyle (0 = Off)

local function SpoilOpt(name, default, minv, maxv)
    local v = GMCD(name)
    if type(v) ~= "number" or v < minv or v > maxv then
        return default
    end
    return math.floor(v)
end

local spoil_alpha = SpoilOpt("SpoilOpacity", 70, 5, 100) / 100
local spoil_style = SpoilOpt("SpoilStyle", 2, 0, 3) -- 0 = Off, 1 = Full Slot, 2 = Bar (Drains), 3 = Frame
spoil_on = (spoil_style ~= 0)
local spoil_theme = SpoilOpt("SpoilTheme", 7, 1, 7)
local spoil_text = SpoilOpt("SpoilText", 2, 0, 2)          -- 0 Off, 1 Percent, 2 Time (bawaan)
local spoil_when = 1                                       -- teks selalu tampil (opsi Text Shows sudah dihapus)
local spoil_tsize = SpoilOpt("SpoilTextSize", 2, 1, 3)     -- 1 Small, 2 Medium, 3 Large
local spoil_tcolour = SpoilOpt("SpoilTextColour", 2, 1, 2) -- 1 White, 2 Match Fill
WDC.timemode = SpoilOpt("SpoilTimeMode", 1, 1, 3)           -- Time Basis: 1 Real (bawaan), 2 Base (durasi dasar), 3 Container (hanya wadah)
WDC.basemode = (WDC.timemode == 2)
WDC.icoopt = SpoilOpt("SpoilInfoIcon", 1, 0, 2)           -- Info Icon: 0 Off, 1 Top Right (bawaan), 2 Top Left
WDC.ico_on = (WDC.icoopt ~= 0)
-- Icon Size (menu Display): 1 Small (bawaan), 2 Medium, 3 Large. Pengali untuk semua ikon status
-- (matahari, salju, panah hijau Fish Box, panah biru desiccant), termasuk geseran posisi panah.
WDC.iconopt = SpoilOpt("IconSize", 1, 1, 3)
WDC.icoscale = ({ 1, 1.2, 1.4 })[WDC.iconopt] or 1
WDC.icosize = 26 * WDC.icoscale   -- ukuran ikon suhu (26 = Small)
WDC.icoout = 8 + ({ 0, 3, 5 })[WDC.iconopt]   -- seberapa jauh ikon keluar dari sudut kotak item (0 = pas di dalam kotak); Medium / Large digeser sedikit lebih ke pojok
WDC.icoleft = (WDC.icoopt == 2)                           -- true = pojok kiri atas
WDC.icotop = true  -- true = ikon di sisi atas, false = sisi bawah
WDC.tiles = setmetatable({}, { __mode = "k" })           -- tile yang menampilkan spoilage (untuk pengecekan berkala)

-- Ikon status kecil di pojok tile. kind = "snow" / "sun" / "up" / "down" / nil (sembunyikan).
-- Salju / matahari = gambar statis (cp_icon). Panah naik / turun = animasi bawaan game (sanity_arrow) dua lapis:
-- siluet hitam di belakang (jadi garis tepi) dan panah berwarna di depan. Bila animasi gagal dibuat, panah
-- tidak ditampilkan (tidak ada gambar cadangan). Dibuat sekali per tile.
WDC.arrowanim = true            -- true = panah animasi bawaan game; false = panah dimatikan
WDC.arrowscale = 1.5 * WDC.icoscale   -- skala panah (1.5 = Small)
WDC.arrowframe = 1.20           -- tebal garis hitam di sekeliling panah (1.0 = tanpa garis; 1.15 tipis, 1.3 tebal)
WDC.arrowx = -5 * WDC.icoscale  -- geser panah ke samping (negatif = ke dalam slot; di pojok kiri arahnya otomatis dibalik)
WDC.arrowy = -8 * WDC.icoscale  -- geser panah (positif = ke atas, negatif = ke dalam slot)
WDC.arrowtint = { 0, 0, 0, 1 }  -- pengali warna panah depan: hitam = isi hanya memakai warna dari arrowcolours
WDC.arrowcolours = {            -- warna isi panah per jenis (nilai 0 sampai 255, dibagi 255)
    up = { 120 / 255, 210 / 255, 110 / 255 },            -- naik (Fish Box): hijau lembut
    down = { 79 / 255, 195 / 255, 247 / 255 },           -- turun (desiccant): cyan
}
WDC.arrowshift = {              -- geser tambahan per jenis { samping, atas }, dikali ukuran ikon
    up = { 0, -5 * WDC.icoscale },                       -- panah naik diturunkan sedikit
    down = { 0, 0 },                                     -- panah turun tidak digeser
}
WDC.arrowanims = { up = "arrow_loop_increase", down = "arrow_loop_decrease" }
WDC.arrowpivot = { 0, 5 }       -- titik tengah gambar panah dari titik asalnya { samping, atas }. Garis hitam lebih tebal di atas daripada bawah = naikkan angka kedua; kebalikannya = turunkan

-- Posisi ikon status di pojok tile. s = ukuran ikon.
WDC.icon_pos = function(self, s)
    local left = self.cp_icoleft
    if left == nil then
        left = WDC.icoleft
    end
    local x = (left and -1 or 1) * ((self.cp_w or 64) / 2 - s / 2 + WDC.icoout)
    local y = (WDC.icotop and 1 or -1) * ((self.cp_h or 64) / 2 - s / 2 + WDC.icoout)
    return x, y
end

-- Tampilkan hanya widget ikon yang aktif (gambar statis salju / matahari, atau panah animasi), sembunyikan yang lain.
WDC.icon_apply = function(self, shown)
    local k = self.cp_icokind
    if self.cp_ico ~= nil then
        if shown and k ~= nil and not self.cp_icoisanim then
            self.cp_ico:Show()
        else
            self.cp_ico:Hide()
        end
    end
    if self.cp_icoanim ~= nil then
        if shown and k ~= nil and self.cp_icoisanim then
            self.cp_icoanim:Show()
        else
            self.cp_icoanim:Hide()
        end
    end
end

-- Pasang warna isi dan posisi kedua lapis panah sesuai jenisnya (naik / turun).
WDC.arrow_style = function(self, kind)
    local a = self.cp_icoanim
    if a == nil then
        return
    end
    local c = WDC.arrowcolours[kind] or { 1, 1, 1 }
    if a.cp_front ~= nil then
        a.cp_front:GetAnimState():SetAddColour(c[1], c[2], c[3], 0)
    end
    local sh = WDC.arrowshift[kind] or { 0, 0 }
    local x, y = WDC.icon_pos(self, WDC.icosize)
    local left = self.cp_icoleft
    if left == nil then
        left = WDC.icoleft
    end
    local sx = left and -1 or 1    -- di pojok kiri, arah "ke dalam slot" pada sumbu x berlawanan
    local S = WDC.arrowscale
    local k = WDC.arrowframe
    local pv = WDC.arrowpivot or { 0, 0 }
    local px = x + sx * (WDC.arrowx + sh[1])
    local py = y + WDC.arrowy + sh[2]
    -- koreksi posisi: garis hitam membesar dari titik tengah panah, jadi tebalnya merata
    a:SetPosition(px + S * (1 - k) * pv[1], py + S * (1 - k) * pv[2], 0)
    if a.cp_front ~= nil then
        a.cp_front:SetPosition((k - 1) * pv[1] / k, (k - 1) * pv[2] / k, 0)
    end
end

WDC.icon_set = function(self, kind, always)
    if kind == nil then
        self.cp_icokind = nil
        WDC.icon_apply(self, false)
        return
    end
    if WDC.icofailed then
        return
    end
    local animname = (WDC.arrowanim and not WDC.animfailed) and WDC.arrowanims[kind] or nil
    self.cp_icoisanim = false
    if animname ~= nil then
        local ok = true
        if self.cp_icoanim == nil then
            local okc, w = pcall(function()
                local UIAnim = require "widgets/uianim"
                local k = WDC.arrowframe
                local tint = WDC.arrowtint
                -- lapis belakang: siluet hitam, sedikit lebih besar (jadi garis tepi)
                local a = self:AddChild(UIAnim())
                a:SetClickable(false)
                local st = a:GetAnimState()
                st:SetBank("sanity_arrow")
                st:SetBuild("sanity_arrow")
                st:PlayAnimation(animname, true)
                st:AnimateWhilePaused(false)
                st:SetMultColour(0, 0, 0, 1)
                a:SetScale(WDC.arrowscale * k, WDC.arrowscale * k, 1)
                a:MoveToFront()
                -- lapis depan: warna isi (hijau / biru), ukuran asli
                local f = a:AddChild(UIAnim())
                f:SetClickable(false)
                local fs = f:GetAnimState()
                fs:SetBank("sanity_arrow")
                fs:SetBuild("sanity_arrow")
                fs:PlayAnimation(animname, true)
                fs:AnimateWhilePaused(false)
                fs:SetMultColour(tint[1], tint[2], tint[3], tint[4])
                f:SetScale(1 / k, 1 / k, 1)
                a.cp_front = f
                return a
            end)
            if okc and w ~= nil then
                self.cp_icoanim = w
                self.cp_icoanimname = animname
                WDC.arrow_style(self, kind)
            else
                WDC.animfailed = true
                print("[Item Status Display] animasi panah gagal dibuat, panah tidak ditampilkan: " .. tostring(w))
                ok = false
            end
        elseif self.cp_icoanimname ~= animname then
            pcall(function()
                local a = self.cp_icoanim
                a:GetAnimState():PlayAnimation(animname, true)
                if a.cp_front ~= nil then
                    a.cp_front:GetAnimState():PlayAnimation(animname, true)
                end
                WDC.arrow_style(self, kind)
            end)
            self.cp_icoanimname = animname
        end
        if ok then
            self.cp_icoisanim = true
        end
    end
    if not self.cp_icoisanim then
        -- gambar statis: hanya ikon suhu (salju / matahari). Panah naik / turun hanya berupa animasi.
        if kind ~= "snow" and kind ~= "sun" then
            self.cp_icokind = nil
            WDC.icon_apply(self, false)
            return
        end
        if self.cp_ico == nil then
            local ok, im = pcall(function()
                local s = WDC.icosize
                local ico = self:AddChild(Image("images/cp_icon.xml", kind .. ".tex"))
                ico:SetClickable(false)
                ico:SetSize(s, s)
                local x, y = WDC.icon_pos(self, s)
                ico:SetPosition(x, y, 0)
                return ico
            end)
            if not ok or im == nil then
                WDC.icofailed = true
                print("[Item Status Display] ikon status gagal dibuat, ikon dimatikan.")
                return
            end
            self.cp_ico = im
            self.cp_icotex = kind
        elseif self.cp_icotex ~= kind then
            pcall(function()
                self.cp_ico:SetTexture("images/cp_icon.xml", kind .. ".tex")
                self.cp_ico:SetSize(WDC.icosize, WDC.icosize)   -- ganti gambar mengembalikan ukuran asli: pasang ulang
            end)
            self.cp_icotex = kind
        end
    end
    self.cp_icokind = kind
    WDC.icon_apply(self, always or self.cp_spoilshown)
end

local spoil_fresh_idx = SpoilOpt("SpoilFreshColour", 1, 1, 18)
local spoil_rotten_idx = SpoilOpt("SpoilRottenColour", 3, 1, 18)
WDC.spoilmid = SpoilOpt("SpoilMidColour", 0, 0, 18)   -- 50% Stale Colour: 0 = Auto (bawaan), 1-18 = warna pilihan
WDC.spoilgrad = (SpoilOpt("SpoilColourGradient", 1, 0, 1) == 1)   -- Colour Gradient: 1 = On (bawaan), 0 = Off (3 warna rata)

-- Ukuran (satuan layar). Bisa disetel ulang dari screenshot.
local SPOIL_FRAME_T = 3           -- tebal maksimum bingkai (bagian menggembung, gaya Frame)
local SPOIL_TXT_SIZES = { 22, 27, 32 }  -- ukuran teks per opsi Text Size: Small, Medium, Large
local SPOIL_TXT_SHRINK = 0.85     -- teks 5 karakter atau lebih (mis. 12.5d) dikecilkan sedikit
local SPOIL_TXT_INSET_X = 3       -- jarak teks dari tepi kanan slot (plus = ke dalam slot)
local SPOIL_TXT_INSET_Y = -2      -- jarak teks dari tepi bawah slot (plus = ke dalam slot)
-- Titik penyinkronan waktu busuk: persen dari game dibulatkan ke 1/62, ke terdekat (terverifikasi di
-- inventoryitem_classified.lua: math.floor(percent * 62 + .5)), jadi 0.5 sudah benar dan tidak perlu disetel ulang.
local SPOIL_TICK_EDGE = 0.5
local SPOIL_TEXT_EDGE = 0.60      -- opsi "<60%": teks muncul saat persen di bawah ini

local SPOIL_TXT_SIZE = SPOIL_TXT_SIZES[spoil_tsize]
local SPOIL_TXT_SIZE_SMALL = math.floor(SPOIL_TXT_SIZE * SPOIL_TXT_SHRINK + 0.5)

-- Permukaan gaya Level: strip dari tepi atas isian ke bawah, digambar di depan ikon, jadi dibuat tipis dan samar.
-- { tinggi, campur putih, alpha dasar }. Strip pertama = tepi tegas, kedua = pemudaran halus ke dalam isian.
local SPOIL_GLOW = {
    { 2, 0.25, 0.45 },
    { 3, 0.10, 0.16 },
}

-- Bingkai gaya Frame: garis polos, tebal rata, 4 sisi menyambung penuh. Warna PERSIS sama dengan tema
-- (tanpa penguatan warna, tanpa pelembutan, alpha penuh).
local SPOIL_FRAME_BASE = 2.5        -- tebal bingkai
local SPOIL_FRAME_INSET = -1       -- jarak bingkai dari tepi ikon (plus = ke dalam)


-- Warna pokok untuk tema Custom. Urutan HARUS sama dengan daftar di modinfo.lua.
local SPOIL_BASE = {
    { 88, 148, 70 },    -- 1 Natural Moss
    { 202, 153, 57 },   -- 2 Natural Turmeric
    { 140, 40, 35 },    -- 3 Natural Brick
    { 19, 255, 0 },     -- 4 Vivid Green
    { 255, 190, 0 },    -- 5 Vivid Gold
    { 255, 20, 0 },     -- 6 Vivid Red
    { 150, 210, 150 },  -- 7 Pastel Green
    { 237, 200, 127 },  -- 8 Pastel Sand
    { 215, 95, 100 },   -- 9 Pastel Rose
    { 60, 200, 190 },   -- 10 Cool Teal
    { 123, 113, 227 },  -- 11 Cool Indigo
    { 230, 70, 140 },   -- 12 Cool Magenta
    { 255, 255, 255 },  -- 13 White
    { 187, 187, 187 },  -- 14 Light Grey
    { 85, 85, 85 },     -- 15 Charcoal
    { 70, 112, 29 },    -- 16 Classic Green
    { 201, 138, 20 },   -- 17 Classic Amber
    { 125, 12, 2 },     -- 18 Classic Red
}

-- Tema bawaan. Tiap segmen = { wilayah, batas bawah persen, warna di persen tinggi, warna di persen rendah }.
-- Wilayah (dari tag game): 1 = fresh (100-50%), 2 = stale (50-20%), 3 = spoiled (20-0%).
-- Segmen di satu wilayah ditulis dari persen tinggi ke rendah.
local SPOIL_THEMES = {
    -- 1 Natural: hijau lumut -> zaitun, kunyit -> oranye bata, merah bata
    { { 1, 0.5, { 88, 148, 70 }, { 150, 165, 70 } }, { 2, 0.2, { 200, 170, 60 }, { 205, 120, 50 } }, { 3, 0, { 190, 75, 50 }, { 140, 40, 35 } } },
    -- 2 Vivid: hijau -> lime, kuning -> oranye, merah (cerah)
    { { 1, 0.5, { 19, 255, 0 }, { 180, 255, 0 } }, { 2, 0.2, { 255, 225, 0 }, { 255, 120, 0 } }, { 3, 0, { 255, 65, 0 }, { 255, 20, 0 } } },
    -- 3 Pastel
    { { 1, 0.5, { 150, 210, 150 }, { 205, 225, 140 } }, { 2, 0.2, { 235, 215, 130 }, { 240, 170, 120 } }, { 3, 0, { 235, 130, 120 }, { 215, 95, 100 } } },
    -- 4 Cool: teal -> biru, ungu, magenta (tanpa merah-hijau)
    { { 1, 0.5, { 60, 200, 190 }, { 70, 150, 220 } }, { 2, 0.2, { 110, 120, 230 }, { 150, 100, 220 } }, { 3, 0, { 200, 90, 200 }, { 230, 70, 140 } } },
    -- 5 White: putih -> abu -> abu gelap
    { { 1, 0.5, { 255, 255, 255 }, { 225, 225, 225 } }, { 2, 0.2, { 200, 200, 200 }, { 160, 160, 160 } }, { 3, 0, { 125, 125, 125 }, { 85, 85, 85 } } },
}
-- 7 Classic: 3 warna asli meter spoilage game (hijau, kuning, merah).
-- Warna asli diambil dari screenshot game (rata-rata dominan slot).
-- Colour Gradient Off: tiga warna rata, berganti langsung di 50% dan 20% (100-50% hijau, 50-20% kuning, 20-0% merah).
-- Colour Gradient On: tiga warna ini jadi titik gradasi hijau -> kuning -> merah (disusun di BuildSpoilRegions).
-- Ubah angka RGB di sini kalau mau menyetel warnanya.
do
    local ORI_GREEN = { 70, 112, 29 }
    local ORI_YELLOW = { 201, 138, 20 }
    local ORI_RED = { 125, 12, 2 }
    -- Tema 7 Classic: tiga warna asli meter spoilage game. Dipakai oleh BuildSpoilRegions
    -- (gradien bila Colour Gradient On, tiga warna rata bila Off).
    WDC.classic = { ORI_GREEN, ORI_YELLOW, ORI_RED }
end

local SPOIL_REGION_TOP = { 1.0, 0.5, 0.2 }

local function SpoilMix(a, b, f)
    return a + (b - a) * f
end

-- Warna tengah otomatis (logika sama dengan durability): dua warna jenuh -> hue tengah lewat
-- busur terpendek (hijau + merah = kuning); kalau ada yang putih -> rata-rata RGB.
local function SpoilAutoMid(a, b)
    local ah, as, av = RGBtoHSV(a[1] / 255, a[2] / 255, a[3] / 255)
    local bh, bs, bv = RGBtoHSV(b[1] / 255, b[2] / 255, b[3] / 255)
    if as >= 0.4 and bs >= 0.4 then
        local dh = bh - ah
        if dh > 180 then
            dh = dh - 360
        elseif dh <= -180 then
            dh = dh + 360
        end
        local r, g, bl = HSVtoRGB(ah + dh / 2, (as + bs) / 2, (av + bv) / 2)
        return { r * 255, g * 255, bl * 255 }
    end
    return { (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2 }
end

-- Susun segmen per wilayah: regions[wilayah] = daftar { lower, upper, hi, lo, idx }.
local function BuildSpoilRegions()
    local defs = SPOIL_THEMES[spoil_theme]
    local A, M, B = nil, nil, nil
    if spoil_theme == 7 then
        -- Classic: hijau, kuning, merah asli game
        A, M, B = WDC.classic[1], WDC.classic[2], WDC.classic[3]
        defs = nil
    elseif defs == nil then
        -- Custom (tema 6)
        A = SPOIL_BASE[spoil_fresh_idx]
        B = SPOIL_BASE[spoil_rotten_idx]
        M = (WDC.spoilmid > 0 and SPOIL_BASE[WDC.spoilmid]) or SpoilAutoMid(A, B)
    end

    if defs == nil then
        if WDC.spoilgrad then
            -- gradasi 100% fresh -> 50% tengah -> 20% rotten, dipotong jadi 3 wilayah
            local function G(s)
                local from, to, f
                if s < 0.5 then
                    from, to, f = A, M, s / 0.5
                else
                    from, to, f = M, B, (s - 0.5) / 0.5
                end
                return { SpoilMix(from[1], to[1], f), SpoilMix(from[2], to[2], f), SpoilMix(from[3], to[3], f) }
            end
            defs = {
                { 1, 0.5, G(0), G(0.30) },
                { 2, 0.2, G(0.42), G(0.68) },
                { 3, 0, G(0.80), G(1) },
            }
        else
            -- tanpa gradien: tepat tiga warna, berganti langsung di 50% dan 20%
            defs = {
                { 1, 0.5, A, A },
                { 2, 0.2, M, M },
                { 3, 0, B, B },
            }
        end
    end

    local regions = { {}, {}, {} }
    for i = 1, #defs do
        local d = defs[i]
        local list = regions[d[1]]
        local upper = SPOIL_REGION_TOP[d[1]]
        if #list > 0 then
            upper = list[#list].lower
        end
        list[#list + 1] = { idx = i, lower = d[2], upper = upper, hi = d[3], lo = d[4] }
    end

    -- tema bawaan tanpa gradien: tiap wilayah dijadikan satu warna rata (warna awal fasenya)
    if not WDC.spoilgrad then
        for r = 1, 3 do
            local list = regions[r]
            if #list > 1 then
                local first = list[1]
                first.lower = list[#list].lower
                first.lo = first.hi
                regions[r] = { first }
            end
        end
    end
    return regions
end

local SPOIL_REGIONS = BuildSpoilRegions()
local spoilfailed = false
local spoiltextfailed = false
local spoilerrlogged = false
local spoilsamples = 0
WDC.dryon = (GMCD("DryingTimer") ~= 0)   -- opsi "Drying Timer" (0 = Off); belum ada = aktif
local SpoilText = nil
if spoil_text ~= 0 or WDC.dryon then
    local okt, mod = pcall(require, "widgets/text")
    if okt then
        SpoilText = mod
    end
end

------------------------------------------------------------------
-- Waktu busuk (opsi Spoilage Text = Time)
--   1. Host sendiri: komponen perishable (perishtime / perishremainingtime), presisi.
--   2. Client: persen x waktu busuk total. Total dicari berurutan dari:
--        a. SPOIL_TIME_EXTRA (tambahan manual)
--        b. SPOIL_TIME_FOOD  (daging, ikan, telur, jamur, biji, dll; dari file prefab game)
--        c. tabel resep game: preparedfoods, preparedfoods_warly, spicedfoods (field perishtime)
--        d. VEGGIES (tabel global game: sayur dan buah, masak, kering, biji, oversized)
--        e. definisi ikan laut (prefabs/oceanfishdef): <ikan>_inv
--   3. Tidak ada datanya (atau tidak pernah busuk): teks jatuh kembali ke persen.
-- Perkiraan pada laju busuk normal (kulkas, musim, hujan, dll tidak dihitung).
------------------------------------------------------------------
-- Tambahan manual: prefab = detik, atau prefab = "NAMA_KUNCI_TUNING". Contoh bentuk:
--   namaprefab = "PERISH_FAST",
local SPOIL_TIME_EXTRA = {
    -- Tambahan dari log (umur dari wiki)
    soil_amender = "PERISH_SUPERFAST",   -- Growth Formula Starter, 3 hari menuju fermentasi penuh
    tree_rock_seed = "PERISH_MED",       -- Boulderbough Seed, 10 hari
    boatpatch_kelp = "PERISH_MED",       -- Kelp Patch, 10 hari
    wortox_reviver = "PERISH_MED",       -- Twintailed Heart, 10 hari
    acorn = "PERISH_PRESERVED",          -- Birchnut, 20 hari
    mosquitomusk = "PERISH_FASTISH",     -- Mosquito Musk, 8 hari (dari mosquitomusk.lua)
    pumpkinhat = "PERISH_FASTISH",          -- Faceless Pumpkin, 8 hari (wiki)
    -- 1 Hari
    berries_juicy_cooked = "PERISH_ONE_DAY",
    crumbs = "PERISH_ONE_DAY",
    -- 2 Hari
    grass_umbrella = "PERISH_TWO_DAY",
    mole = "PERISH_TWO_DAY",
    wobster_sheller_land = "PERISH_TWO_DAY",
    bee = "PERISH_TWO_DAY",
    killerbee = "PERISH_TWO_DAY",
    mosquito = "PERISH_TWO_DAY",
    berries_juicy = "PERISH_TWO_DAY",
    snowball_item = "PERISH_TWO_DAY",
    -- 3 Hari
    watermelonhat = "PERISH_SUPERFAST",
    ice = "PERISH_SUPERFAST",
    pondfish = "PERISH_SUPERFAST",
    wobster_sheller_dead = "PERISH_SUPERFAST",
    cactus_flower = "PERISH_SUPERFAST",
    rock_avocado_fruit_ripe = "PERISH_SUPERFAST",
    glommerflower = "PERISH_SUPERFAST",
    berries_cooked = "PERISH_SUPERFAST",
    fig_cooked = "PERISH_SUPERFAST",
    kelp_cooked = "PERISH_SUPERFAST",
    -- 6 Hari
    flowerhat = "PERISH_FAST",
    petals = "PERISH_FAST",
    petals_evil = "PERISH_FAST",
    foliage = "PERISH_FAST",
    firenettles = "PERISH_FAST",
    forgetmelots = "PERISH_FAST",
    tillweed = "PERISH_FAST",
    succulent_picked = "PERISH_FAST",
    moonbutterflywings = "PERISH_FAST",
    butterflywings = "PERISH_FAST",
    moon_tree_blossom = "PERISH_FAST",
    lightbulb = "PERISH_FAST",
    wormlight_lesser = "PERISH_FAST",
    milkywhites = "PERISH_FAST",
    eel = "PERISH_FAST",
    pondeel = "PERISH_FAST",
    froglegs = "PERISH_FAST",
    acorn_cooked = "PERISH_FAST",
    trunk_summer = "PERISH_FAST",
    trunk_winter = "PERISH_FAST",
    rock_avocado_fruit_ripe_cooked = "PERISH_FAST",
    berries = "PERISH_FAST",
    cave_banana_cooked = "PERISH_FAST",
    fig = "PERISH_FAST",
    kelp = "PERISH_FAST",
    blue_mushroomhat = "PERISH_FAST",         -- Nama asli Blue Funcap (6 Hari)
    green_mushroomhat = "PERISH_FAST",        -- Nama asli Green Funcap (6 Hari)
    red_mushroomhat = "PERISH_FAST",           -- Nama asli Red Funcap (6 Hari)
    moon_mushroomhat = "PERISH_FAST",
    -- 10 Hari
    hambat = "PERISH_MED",
    wormlight = "PERISH_MED",
    moon_cap = "PERISH_MED",
    moon_cap_cooked = "PERISH_MED",
    ancientfruit_nightvision = "PERISH_MED",
    ancientfruit_nightvision_cooked = "PERISH_MED",
    froglegs_cooked = "PERISH_MED",
    eel_cooked = "PERISH_MED",
    wobster_sheller_dead_cooked = "PERISH_MED",
    royal_jelly = "PERISH_MED",
    cave_banana = "PERISH_MED",
    yotp_food1 = "PERISH_MED",
    yotp_food2 = "PERISH_MED",
    yotp_food3 = "PERISH_MED",
    yotr_food1 = "PERISH_MED",
    yotr_food2 = "PERISH_MED",
    yotr_food3 = "PERISH_MED",
    yotr_food4 = "PERISH_MED",
    -- 15 Hari
    hawaiianshirt = "PERISH_SLOW",
    trunk_cooked = "PERISH_SLOW",
    -- Powder Cake (9.000.000 detik) lol
    powcake = 9000000,
    powcake_spice_sugar = 9000000,
    powcake_spice_salt = 9000000,
    powcake_spice_garlic = 9000000,
    powcake_spice_chili = 9000000,
    -- ===== Koreksi (menimpa entri lama di atas) =====
    -- Dari file game (hats.lua, hareball.lua, tuning.lua)
    mermhat = "PERISH_SLOW",                -- Clever Disguise, 15 hari
    ghostflowerhat = "PERISH_MED",          -- Wraith's Wreath, 10 hari
    kelphat = "PERISH_FAST",                -- Kelp Crown, 6 hari
    hareball = "PERISH_FAST",               -- Hare Ball, 6 hari
    icehat = "PERISH_FASTISH",              -- Ice Cube, 8 hari
    batnosehat = "BATNOSEHAT_PERISHTIME",   -- 0,5 hari
    rabbithat = "RABBIT_PERISH_TIME",       -- Warren Wreath, 5 hari
    armor_carrotlure = "ARMOR_CARROTLURE_PERISHTIME", -- Coat of Carrots, 25 menit
    spore_tall = "PERISH_SLOW",             -- 15 hari di inventory (wiki); di dunia 90 detik tapi tidak ditampilkan
    spore_medium = "PERISH_SLOW",
    spore_small = "PERISH_SLOW",
    canary = "BIRD_PERISH_TIME",
    crow = "BIRD_PERISH_TIME",
    robin = "BIRD_PERISH_TIME",
    robin_winter = "BIRD_PERISH_TIME",
    puffin = "BIRD_PERISH_TIME",
    bird_mutant = "BIRD_PERISH_TIME",
    bird_mutant_spitter = "BIRD_PERISH_TIME",
    mutatedbird = "BIRD_PERISH_TIME",       -- Bright-Beaked Bird
    canary_poisoned = 2400,                 -- 5 hari (wiki)
    butterfly = "BUTTERFLY_PERISH_TIME",    -- 3 hari
    moonbutterfly = "PERISH_TWO_DAY",       -- 2 hari (wiki)
    -- Dari wiki (tidak ada key tuning-nya)
    wx78_foodbrick = "PERISH_ONE_DAY",      -- Nutribrick basah, 1 hari
    carnivalfood_corntea = "PERISH_SUPERFAST", -- Corny Slush, 3 hari
    wobster_moonglass_land = 1920,          -- 4 hari
    lightflier = "PERISH_TWO_DAY",          -- 2 hari
    -- 5 Hari (2400 detik), sesuai wiki
    carrat = 2400,                          -- 5 hari
    rabbit = 2400,
    lightcrab = 2400,
    spider = 2400,
    spider_warrior = 2400,
    spider_hider = 2400,
    spider_spitter = 2400,
    spider_dropper = 2400,
    spider_moon = 2400,
    spider_healer = 2400,
    spider_water = 2400,
}

-- prefab = nama kunci TUNING. Disalin dari SetPerishTime(...) di file prefab game.
local SPOIL_TIME_FOOD = {
    -- meats.lua
    meat = "PERISH_FAST",
    cookedmeat = "PERISH_MED",
    meat_dried = "PERISH_PRESERVED",
    monstermeat = "PERISH_FAST",
    cookedmonstermeat = "PERISH_SLOW",
    monstermeat_dried = "PERISH_PRESERVED",
    smallmeat = "PERISH_FAST",
    cookedsmallmeat = "PERISH_MED",
    smallmeat_dried = "PERISH_PRESERVED",
    drumstick = "PERISH_FAST",
    drumstick_cooked = "PERISH_MED",
    batwing = "PERISH_FAST",
    batwing_cooked = "PERISH_MED",
    plantmeat = "PERISH_FAST",
    plantmeat_cooked = "PERISH_MED",
    fishmeat_small = "PERISH_SUPERFAST",
    fishmeat_small_cooked = "PERISH_FAST",
    fishmeat_small_dried = "PERISH_SLOW",
    fishmeat = "PERISH_SUPERFAST",
    fishmeat_cooked = "PERISH_FAST",
    fishmeat_dried = "PERISH_SLOW",
    humanmeat = "PERISH_FAST",
    humanmeat_cooked = "PERISH_SLOW",
    humanmeat_dried = "PERISH_PRESERVED",
    barnacle = "PERISH_FAST",
    barnacle_cooked = "PERISH_SLOW",
    batnose = "PERISH_FAST",
    batnose_cooked = "PERISH_MED",
    mitegland = "PERISH_FAST",
    mitegland_cooked = "PERISH_FAST",
    -- fish.lua, egg.lua, tallbirdegg.lua, mushrooms.lua, seeds.lua
    fish = "PERISH_SUPERFAST",
    fish_cooked = "PERISH_FAST",
    bird_egg = "PERISH_MED",
    bird_egg_cooked = "PERISH_FAST",
    tallbirdegg_cooked = "PERISH_FAST",
    red_cap = "PERISH_MED",
    red_cap_cooked = "PERISH_MED",
    green_cap = "PERISH_MED",
    green_cap_cooked = "PERISH_MED",
    blue_cap = "PERISH_MED",
    blue_cap_cooked = "PERISH_MED",
    seeds = "PERISH_SUPERSLOW",
    seeds_cooked = "PERISH_MED",
    -- bullkelp_root.lua, butter.lua, cutlichen.lua, goatmilk.lua, honey.lua
    bullkelp_root = "PERISH_SUPERSLOW",
    butter = "PERISH_SUPERSLOW",
    cutlichen = "PERISH_TWO_DAY",
    goatmilk = "PERISH_FAST",
    honey = "PERISH_SUPERSLOW",
}

local SPOIL_RECIPE_NAMES = { "preparedfoods", "preparedfoods_warly", "spicedfoods" }
local SPOIL_TIME_MAX_DAYS = 100   -- lebih dari ini dianggap tidak busuk (mis. powcake 9000000 detik): tampil persen

-- Item berumur super panjang: dikecualikan dari batas di atas, ditampilkan dalam tahun / abad.
local SPOIL_LONGLIFE = {
    powcake = true,
    powcake_spice_sugar = true,
    powcake_spice_salt = true,
    powcake_spice_garlic = true,
    powcake_spice_chili = true,
}
-- Format: 1 = "267Yrs"  |  2 = "2.67Cent" (mulai 100 tahun ke atas; di bawahnya tetap "99Yrs")
local LONGLIFE_FORMAT = 1
-- 1 tahun = berapa hari DST (70 = pengaturan musim standar: 20 + 15 + 20 + 15)
local LONGLIFE_YEAR_DAYS = 70

-- Tabel data dimuat saat pertama kali dibutuhkan di dalam game, bukan saat mod dimuat, supaya TUNING
-- dan modul game sudah siap.
local spoilrecipes = nil
local function LoadSpoilRecipes()
    spoilrecipes = {}
    for i = 1, #SPOIL_RECIPE_NAMES do
        local name = SPOIL_RECIPE_NAMES[i]
        local ok, tbl = pcall(require, name)
        if ok and type(tbl) == "table" then
            spoilrecipes[#spoilrecipes + 1] = tbl
            WDC.ilog("[Item Status Display] data waktu busuk: " .. name .. " dimuat")
        else
            print("[Item Status Display] data waktu busuk: " .. name .. " GAGAL dimuat (" .. tostring(tbl) .. ")")
        end
    end
end

-- Sayur dan buah: tabel global VEGGIES milik game (prefabs/veggies.lua).
--   <nama> = perishtime, <nama>_cooked = cooked_perishtime, <nama>_dried = dryable.perish,
--   <nama>_seeds = PERISH_SUPERSLOW, <nama>_oversized = perishtime x 4.
local function SpoilVeggieTime(prefab)
    local okv, veg = pcall(function() return rawget(_G, "VEGGIES") end)
    if not okv or type(veg) ~= "table" then
        return nil
    end

    local v = veg[prefab]
    if type(v) == "table" then
        return v.perishtime
    end

    local base = prefab:match("^(.+)_cooked$")
    if base ~= nil and type(veg[base]) == "table" then
        return veg[base].cooked_perishtime
    end
    base = prefab:match("^(.+)_dried$")
    if base ~= nil and type(veg[base]) == "table" and type(veg[base].dryable) == "table" then
        return veg[base].dryable.perish
    end
    base = prefab:match("^(.+)_seeds$")
    if base ~= nil and type(veg[base]) == "table" then
        return TUNING.PERISH_SUPERSLOW
    end
    base = prefab:match("^(.+)_oversized$")
    if base ~= nil and type(veg[base]) == "table" and type(veg[base].perishtime) == "number" then
        return veg[base].perishtime * 4
    end
    return nil
end

-- Ikan laut (prefabs/oceanfish.lua): setiap <ikan>_inv memakai PERISH_ONE_DAY.
local function SpoilOceanFishTime(prefab)
    local base = prefab:match("^(.+)_inv$")
    if base == nil then
        return nil
    end
    local ok, defs = pcall(require, "prefabs/oceanfishdef")
    if ok and type(defs) == "table" and type(defs.fish) == "table" then
        for _, fd in pairs(defs.fish) do
            if type(fd) == "table" and fd.prefab == base then
                return TUNING.PERISH_ONE_DAY
            end
        end
    end
    return nil
end

local spoilperish = {}   -- prefab -> detik total, atau false bila tidak ada data

local function SpoilPerishTotal(prefab)
    if type(prefab) ~= "string" then
        return nil
    end
    local c = spoilperish[prefab]
    if c == nil then
        if spoilrecipes == nil then
            LoadSpoilRecipes()
        end

        local t = SPOIL_TIME_EXTRA[prefab]
        if t == nil then
            t = SPOIL_TIME_FOOD[prefab]
        end
        if type(t) == "string" then
            t = TUNING[t]
        end
        if type(t) ~= "number" then
            t = nil
            for i = 1, #spoilrecipes do
                local r = spoilrecipes[i][prefab]
                if type(r) == "table" and type(r.perishtime) == "number" then
                    t = r.perishtime
                    break
                end
            end
        end
        if type(t) ~= "number" then
            t = SpoilVeggieTime(prefab)
        end
        if type(t) ~= "number" then
            t = SpoilOceanFishTime(prefab)
        end

        if type(t) == "number" and t > 0 then
            c = t
            WDC.ilog("[Item Status Display] waktu busuk " .. prefab .. ": " .. t .. " detik")
        else
            c = false
            WDC.ilog("[Item Status Display] waktu busuk " .. prefab .. ": tidak ada data, tampil persen")
        end
        spoilperish[prefab] = c
    end
    return c or nil
end

-- Sisa waktu (detik) atau nil bila tidak diketahui / tidak pernah busuk.
-- pe = persen efektif (sudah dikoreksi tag).
-- Skala waktu angka asli game -> waktu sebenarnya. Spore di game selalu punya perishtime 90 detik,
-- tapi saat masuk inventory laju busuknya diperlambat (SetLocalMultiplier) sehingga umur aslinya 15 hari.
WDC.hostscale = function(prefab)
    if type(prefab) == "string" and (string.sub(prefab, 1, 6) == "spore_" or prefab == "moonstorm_spark") then
        return TUNING.PERISH_SLOW / (TUNING.SEG_TIME * 3)
    end
    return 1
end
-- Moon Gleam memakai pengali yang sama dengan spore di atas (SEG_TIME * 3 / PERISH_SLOW saat dipegang). Bedanya, waktu dasarnya
-- bukan 90 detik tetap melainkan TUNING.SPARK_PERISH_TIME, jadi total efektifnya tidak sama dengan satu nama PERISH_*
-- (spore: tepat PERISH_SLOW, 15 hari) dan dihitung dengan rumus: waktu dasar / pengali = 60 hari. Cadangan 60 hari bila TUNING
-- tak terbaca. Dipakai SpoilPerishTotal lewat SPOIL_TIME_EXTRA (diisi di sini, dibaca saat item pertama kali tampil).
SPOIL_TIME_EXTRA.moonstorm_spark = (type(TUNING.SPARK_PERISH_TIME) == "number" and type(TUNING.SEG_TIME) == "number"
    and type(TUNING.PERISH_SLOW) == "number" and TUNING.SPARK_PERISH_TIME > 0)
    and (TUNING.SPARK_PERISH_TIME * TUNING.PERISH_SLOW / (TUNING.SEG_TIME * 3))
    or (60 * DaySeconds())

-- ===== Pengali laju busuk dari WADAH (meniru aturan perishable.lua milik game) =====
-- 1 = normal | 0.5 = 2x awet (Ice Box, Ice Chester) | 0.25 = 4x awet (Salt Box) | 1.5 = lebih cepat (Shadow Chester)
-- Wadah tempat item berada: host memakai pemilik asli, client memakai wadah dari slot tile.
WDC.holder = function(tile, item)
    local ii = item.components ~= nil and item.components.inventoryitem or nil
    if ii ~= nil and ii.owner ~= nil then
        return ii.owner
    end
    local slot = tile ~= nil and tile.parent or nil
    local cont = slot ~= nil and slot.container or nil
    local ce = cont ~= nil and cont.inst or nil
    if ce ~= nil and ce.HasTag ~= nil then
        return ce
    end
    return nil
end

WDC.tfspan = 480   -- rentang perataan pengali suhu (detik, kira-kira satu hari game)

-- Pengali suhu yang DIHALUSKAN: suhu naik-turun melewati 0 / 70 derajat saat peralihan musim (pagi lalu sore),
-- jadi pengali (x0.75 / x1 / x1.25) dirata-ratakan sekitar satu hari game supaya angka waktu tidak berkedip.
WDC.tempstep = function(a)
    local f = 1
    if a < 0 then
        f = TUNING.PERISH_WINTER_MULT
    elseif a > TUNING.OVERHEAT_TEMP then
        f = TUNING.PERISH_SUMMER_MULT
    end
    local now = GetTime()
    -- Lama waktu sejak pembaruan terakhir: waktu game (hari) supaya tidur / skip waktu ikut dihitung,
    -- diambil yang lebih besar dari waktu nyata. Cadangan: waktu nyata saja.
    local st = TheWorld ~= nil and TheWorld.state or nil
    local season = st ~= nil and st.season or nil
    local days = nil
    if st ~= nil and type(st.cycles) == "number" and type(st.time) == "number" then
        days = st.cycles + st.time
    end
    local dt = now - (WDC.tft or now)
    if days ~= nil and WDC.tfd ~= nil then
        local gdt = (days - WDC.tfd) * (TUNING.TOTAL_DAY_TIME or 480)
        if gdt > dt and gdt < 20 * (TUNING.TOTAL_DAY_TIME or 480) then
            dt = gdt
        end
    end
    if WDC.tf == nil or (season ~= nil and WDC.tfseason ~= nil and season ~= WDC.tfseason) then
        WDC.tf = f                      -- pertama kali atau musim berganti: pakai nilai saat ini
    else
        WDC.tf = WDC.tf + (f - WDC.tf) * (1 - math.exp(-dt / WDC.tfspan))
    end
    WDC.tft = now
    WDC.tfd = days
    WDC.tfseason = season
    WDC.tfi = f                         -- pengali suhu saat ini (tanpa dihaluskan)
end

WDC.tempmult = function()
    return WDC.tf or 1
end

-- Suhu udara untuk hitungan busuk. Game memakai suhu, bukan nama musim:
-- di bawah 0 derajat busuk x0.75 (lebih awet), di atas OVERHEAT_TEMP (70) busuk x1.25 (lebih cepat).
-- Di dimensi saku (Shadow Chester) game memakai suhu dunia. Hasil disimpan 1 detik supaya ringan.
WDC.ambient = function(pocket)
    local w = TheWorld ~= nil and TheWorld.state ~= nil and TheWorld.state.temperature or nil
    if type(w) ~= "number" then
        return nil
    end
    if pocket then
        return w
    end
    local now = GetTime()
    if WDC.ambt ~= nil and now - WDC.ambt < 1 then
        return WDC.amb
    end
    local a = w
    local p = ThePlayer
    if type(GetTemperatureAtXZ) == "function" and p ~= nil and p.Transform ~= nil then
        local x, y, z = p.Transform:GetWorldPosition()
        local ok, v = pcall(GetTemperatureAtXZ, x, z)
        if ok and type(v) == "number" and math.abs(v - w) < 40 then
            a = v
        end
    end
    WDC.ambt = now
    WDC.amb = a
    WDC.tempstep(a)
    local cat = (a < 0 and "dingin x" .. tostring(TUNING.PERISH_WINTER_MULT))
        or (a > TUNING.OVERHEAT_TEMP and "panas x" .. tostring(TUNING.PERISH_SUMMER_MULT))
        or "normal x1"
    if WDC.ambcat ~= cat then
        WDC.ambcat = cat
        WDC.ilog("[Item Status Display] suhu untuk busuk: " .. string.format("%.1f", a) .. " (" .. cat
            .. ", rata-rata x" .. string.format("%.2f", WDC.tf or 1) .. ")")
    end
    return a
end

-- Mushlight / Glowcap berisi item bertag "fulllighter" (mis. Enlightened Shard): busuk berhenti total.
-- Dibaca dari isi wadah (replica), jadi jalan di host maupun client.
WDC.glowholder = function(holder)
    if holder == nil or (holder.prefab ~= "mushroom_light" and holder.prefab ~= "mushroom_light2") then
        return false
    end
    local ok, res = pcall(function()
        local items = nil
        local rep = holder.replica ~= nil and holder.replica.container or nil
        if rep ~= nil and rep.GetItems ~= nil then
            items = rep:GetItems()
        end
        if items == nil and holder.components ~= nil and holder.components.container ~= nil then
            items = holder.components.container.slots
        end
        if items ~= nil then
            for _, it in pairs(items) do
                if it ~= nil and it.HasTag ~= nil and it:HasTag("fulllighter") then
                    WDC.glowseen = WDC.glowseen or {}
                    if not WDC.glowseen[it.prefab] then
                        WDC.glowseen[it.prefab] = true
                        WDC.ilog("[Item Status Display] fulllighter terdeteksi di " .. tostring(holder.prefab) .. ": " .. tostring(it.prefab))
                    end
                    return true
                end
            end
        end
        return false
    end)
    return ok and res == true
end

WDC.glowlit = function(tile, item)
    if item == nil then
        return false
    end
    return WDC.glowholder(WDC.holder(tile, item))
end

-- Warna Enlightened Shard dari nama gambar inventory-nya (alterguardianhatshard_red / _green / _blue, ditambah "_open" bila
-- dibuka). Nama gambar dikirim server ke client untuk menggambar ikon, jadi terbaca di client tanpa membuka shard.
-- Hasil: "red" / "green" / "blue", atau nil bila shard polos atau tidak terbaca.
WDC.shardcolour = function(it)
    local found = nil
    pcall(function()
        local rep = it.replica ~= nil and it.replica.inventoryitem or nil
        if rep == nil or rep.GetImage == nil then
            return
        end
        local img = rep:GetImage()
        local names = { "red", "green", "blue" }
        if type(img) == "string" then
            for i = 1, 3 do
                if string.find(img, "_" .. names[i], 1, true) then
                    found = names[i]
                    break
                end
            end
        elseif type(img) == "number" then
            -- nama gambar bisa tiba sebagai angka hash: cocokkan dengan hash nama yang mungkin
            for i = 1, 3 do
                local base = "alterguardianhatshard_" .. names[i]
                local ok, a, b = pcall(function() return hash(base .. ".tex"), hash(base .. "_open.tex") end)
                if ok and (img == a or img == b) then
                    found = names[i]
                    break
                end
            end
        end
        WDC.shardlog = WDC.shardlog or {}
        local key = tostring(img)
        if WDC.shardlog[key] == nil and (WDC.shardlogn or 0) < 8 then
            WDC.shardlog[key] = true
            WDC.shardlogn = (WDC.shardlogn or 0) + 1
            WDC.ilog("[Item Status Display] gambar shard: " .. type(img) .. " " .. key .. " -> warna " .. tostring(found))
        end
    end)
    return found
end

-- Tema warna item di Mushlight / Glowcap: warna shard berwarna di dalamnya (nil = tema teal biasa).
-- Wadah lain (Shard, Crown) tidak pernah memakai tema ini.
WDC.glowtheme = function(tile, item)
    local hd = WDC.holder(tile, item)
    if hd == nil or (hd.prefab ~= "mushroom_light" and hd.prefab ~= "mushroom_light2") then
        return nil
    end
    local res = nil
    pcall(function()
        local items = nil
        local rep = hd.replica ~= nil and hd.replica.container or nil
        if rep ~= nil and rep.GetItems ~= nil then
            items = rep:GetItems()
        end
        if items == nil and hd.components ~= nil and hd.components.container ~= nil then
            items = hd.components.container.slots
        end
        if items == nil then
            return
        end
        for i = 1, 12 do
            local it = items[i]
            if it ~= nil and it.HasTag ~= nil and it:HasTag("fulllighter") then
                local c = WDC.shardcolour(it)
                if c ~= nil then
                    res = c
                    return
                end
            end
        end
    end)
    return res
end

-- Pengali laju busuk mentah dari wadah, suhu, dan pemakai (meniru aturan perishable.lua milik game).
-- WDC.unfreeze = true: hitung "seandainya tidak dijeda" (beku / fulllighter), dipakai WDC.pausehold untuk menahan angka waktu.
WDC.perishmultraw = function(tile, item)
    local holder = WDC.holder(tile, item)
    local m = 1
    local pocket = false
    if holder ~= nil and holder.HasTag ~= nil then
        pocket = holder:HasTag("pocketdimension_container")
        local pv = holder.components ~= nil and holder.components.preserver or nil
        if pv ~= nil then
            m = pv:GetPerishRateMultiplier(item)          -- host: angka asli wadah (Salt Box, dll)
            if m == 0 and WDC.unfreeze and WDC.alwayspause[holder.prefab] then
                m = 1                                         -- hitung "seandainya tidak dijeda": laju biasa seperti di inventory
            end
            if m == 0 and WDC.unfreeze and (holder.prefab == "mushroom_light" or holder.prefab == "mushroom_light2") then
                -- hitung "seandainya fulllighter tidak ada": laju Mushlight biasa
                m = type(TUNING.PERISH_MUSHROOM_LIGHT_MULT) == "number" and TUNING.PERISH_MUSHROOM_LIGHT_MULT or 0.25
            end
        elseif holder:HasTag("saltbox") then
            m = TUNING.PERISH_SALTBOX_MULT                -- client: Salt Box dikenali dari tag
        elseif holder.prefab == "fish_box" then
            -- Fish Box tidak punya tag; dikenali dari nama prefab. Angkanya dibaca langsung dari game.
            m = type(TUNING.FISH_BOX_PRESERVER_RATE) == "number" and TUNING.FISH_BOX_PRESERVER_RATE or 0
            if not WDC.fishlogged then
                WDC.fishlogged = true
                WDC.ilog("[Item Status Display] Fish Box: FISH_BOX_PRESERVER_RATE = " .. tostring(TUNING.FISH_BOX_PRESERVER_RATE))
            end
        elseif holder.prefab == "mushroom_light" or holder.prefab == "mushroom_light2" then
            -- Mushlight / Glowcap: busuk x0.25 (angka dibaca dari game), berlaku walau lampu mati;
            -- ada item fulllighter di dalam = 0 (busuk berhenti, ditandai latar penuh + teks dicoret)
            if WDC.glowholder(holder) and not WDC.unfreeze then
                m = 0
            else
                m = type(TUNING.PERISH_MUSHROOM_LIGHT_MULT) == "number" and TUNING.PERISH_MUSHROOM_LIGHT_MULT or 0.25
            end
        elseif WDC.alwayspause[holder.prefab] then
            m = WDC.unfreeze and 1 or 0                   -- Enlightened Shard / Crown: busuk berhenti total (preserver 0)
        elseif holder:HasTag("fridge") then
            if item:HasTag("frozen") and not WDC.unfreeze and not holder:HasAnyTag("nocool", "lowcool") then
                m = TUNING.PERISH_COLD_FROZEN_MULT        -- 0: barang beku tidak busuk
            else
                m = TUNING.PERISH_FRIDGE_MULT             -- Ice Box, Ice Chester, Insulated Pack
            end
        elseif holder:HasTag("foodpreserver") then
            m = TUNING.PERISH_FOOD_PRESERVER_MULT         -- Warly's pouch: x0.75
        end
        -- Tag "spoiler" = x1.5: Shadow Chester, dan pemakai topi jamur (hats.lua: barang di inventory utamanya ikut).
        -- Topi jamur yang sedang dipakai dihitung terpisah di WDC.perishmult (semua mode), jadi dilewati di sini.
        local wornhat = WDC.mushhats[item.prefab] and IsEquippedItem(item)
        if holder:HasTag("spoiler") and not wornhat then
            m = m * TUNING.PERISH_GROUND_MULT
        end
    end

    -- suhu udara (musim dingin / panas), berlaku juga untuk item di dalam wadah
    local amb = WDC.ambient(pocket)
    if amb ~= nil then
        if amb < 0 and item:HasTag("frozen") and not WDC.unfreeze then
            m = TUNING.PERISH_COLD_FROZEN_MULT            -- barang beku tidak busuk saat dingin (langsung, tidak dihaluskan)
        elseif WDC.timemode == 1 then
            m = m * WDC.tempmult()                        -- pengali suhu rata-rata (dihaluskan); hanya mode Real
        end
    end
    m = m * TUNING.PERISH_GLOBAL_MULT

    if WDC.logmode >= 1 and holder ~= nil and holder ~= ThePlayer and not WDC.unfreeze then      -- jangan catat saat hitung "seandainya tidak dijeda"
        local key = tostring(holder.prefab) .. "/" .. tostring(m)
        if item.cp_mlog ~= key then
            item.cp_mlog = key
            print("[Item Status Display] pengali wadah " .. tostring(item.prefab) .. " di " .. tostring(holder.prefab)
                .. ": x" .. tostring(m) .. " (fridge=" .. tostring(holder:HasTag("fridge"))
                .. " saltbox=" .. tostring(holder:HasTag("saltbox"))
                .. " spoiler=" .. tostring(holder:HasTag("spoiler")) .. ")")
        end
    end
    return m
end

-- Topi jamur (red / blue / green / moon): saat dipakai, pemakainya diberi tag "spoiler" (hats.lua, mushroom_onequip), jadi
-- topinya busuk x1.5 (TUNING.PERISH_GROUND_MULT): 6 hari penuh menjadi 4 hari saat dipakai.
WDC.mushhats = { red_mushroomhat = true, blue_mushroomhat = true, green_mushroomhat = true, moon_mushroomhat = true }
-- Wadah yang SELALU menghentikan busuk isinya (preserver pengali 0, tanpa syarat): Enlightened Shard (alterguardianhatshard.lua)
-- dan Enlightened Crown (hats.lua, fns.alterguardian).
WDC.alwayspause = { alterguardianhatshard = true, alterguardianhat = true }

WDC.perishmult = function(tile, item)
    local ok, m = pcall(WDC.perishmultraw, tile, item)
    if ok and type(m) == "number" then
        -- Time Basis = Base: abaikan pengaruh wadah, suhu, hujan, dan pemakai topi jamur (barang di inventory tidak berubah).
        -- Hanya keadaan khusus yang tetap berlaku: barang beku (tidak busuk, m = 0) dan Fish Box (kesegaran pulih, m < 0).
        if WDC.basemode and m > 0 then
            m = 1
        end
        -- Topi jamur yang sedang DIPAKAI: x1.5 di SEMUA mode Time Basis (Real, Base, Container), karena ini sifat topinya,
        -- bukan pengaruh lingkungan. Aturan "spoiler" di perishmultraw melewati topi ini supaya tidak dihitung dua kali.
        if m > 0 and WDC.mushhats[item.prefab] and IsEquippedItem(item) then
            m = m * TUNING.PERISH_GROUND_MULT
        end
        return m
    end
    return 1
end

local function SpoilRemaining(item, pe, tile)
    local rem, exact, total = nil, false, nil
    local comps = item.components
    local per = comps ~= nil and comps.perishable or nil
    if per ~= nil and type(per.perishtime) == "number" and per.perishtime > 0 then
        local scale = WDC.hostscale(item.prefab)
        total = per.perishtime * scale
        rem = per.perishremainingtime
        if type(rem) == "number" then
            rem = rem * scale
            exact = true
        else
            rem = pe * total
        end
    else
        total = SpoilPerishTotal(item.prefab)
        if total ~= nil then
            rem = pe * total
        end
    end

    if rem ~= nil and rem > SPOIL_TIME_MAX_DAYS * DaySeconds() and not SPOIL_LONGLIFE[item.prefab] then
        return nil
    end

    -- pengali wadah: sisa waktu dan total waktu dibagi laju busuk (0.5 -> 2x lebih lama)
    local mult = 1
    if rem ~= nil then
        mult = WDC.perishmult(tile, item)
        if mult == 0 then
            return nil                                -- beku / fulllighter: tidak busuk; waktu yang tampil ditahan oleh WDC.pausehold
        end
        if mult < 0 then
            -- Fish Box dkk: kesegaran PULIH. Yang dihitung = waktu sampai segar penuh (detik nyata).
            -- total tetap satuan game (tidak dibagi), SpoilSync yang membaginya.
            return (total - rem) / (-mult), exact, total, mult
        end
        if mult ~= 1 then
            rem = rem / mult
            if total ~= nil then
                total = total / mult
            end
        end
    end
    -- kedua: apakah angka ini asli (bukan hasil dari persen), ketiga: total waktu busuk, keempat: pengali wadah
    return rem, exact, total, mult
end

-- Simple  : >= 10 hari -> hari bulat tanpa "+" ("24d", dibulatkan ke 0.1 hari dulu seperti Detailed); 1-10 hari -> desimal ("9.9d", "8.7d");
--           < 1 hari -> menit saja ("7m"); < 1 menit -> detik ("45s").
-- Detailed: >= 1 hari -> hari desimal (24.4d); < 1 hari -> menit+detik (7m20s); < 1 menit -> detik.
-- Parameter full = true memaksa format Detailed walau pengaturan Simple (dipakai item Fish Box dan item yang sedang dipakai; lihat WDC.fullfmt).
local function SpoilFormatTime(sec, full)
    WDC.lastsec = sec    -- angka terakhir yang diformat jadi teks waktu (dipakai SetSpoilTextString / WDC.pausehold)
    if sec < 0 then sec = 0 end
    -- Item berumur super panjang (di atas batas SPOIL_TIME_MAX_DAYS): tahun / abad
    if sec > SPOIL_TIME_MAX_DAYS * DaySeconds() * 4 then   -- x4 supaya Salt Box tidak dianggap "tahun"
        local years = math.floor(sec / (LONGLIFE_YEAR_DAYS * DaySeconds()))
        if LONGLIFE_FORMAT == 2 and years >= 100 then
            return string.format("%.2fCent", years / 100)
        end
        return years .. "yr"
    end
    local simple = (WDC.spoilfmt ~= 2) and not full   -- full = item sedang dipakai: selalu durasi penuh
    if sec >= DaySeconds() then
        -- Di bawah 10 hari: selalu tampil detail (9.9d, 8.7d) walau format Simple
        if sec < 10 * DaySeconds() then
            return FormatDays(sec, false)
        end
        -- 10 hari ke atas, Simple: bulatkan dulu ke 0.1 hari (sama dengan Detailed), lalu ambil bilangan bulat
        -- ke bawah tanpa "+". Item baru dibuat (19.99 hari) tampil "20d", konsisten dengan Detailed.
        if simple then
            local days = math.floor(sec / DaySeconds() * 10 + 0.5) / 10
            return string.format("%dd", math.floor(days))
        end
        return FormatDays(sec, false)
    end
    -- Di bawah 1 hari: Simple = menit saja ("7m"); detik tetap "45s"
    return (FormatMinSec(sec, simple))
end

-- Wilayah dari tag game: 1 fresh (>= 50%), 2 stale (20-50%), 3 spoiled (<= 20%).
local function SpoilRegion(item)
    if item:HasTag("spoiled") then
        return 3
    elseif item:HasTag("stale") then
        return 2
    end
    return 1
end

-- Persen efektif: persen dari game dikoreksi supaya cocok dengan tag (tag berganti persis di batas,
-- sedangkan persen di client dibulatkan ke 1/62).
local function SpoilEffective(region, p)
    if region == 3 then
        if p > 0.2 then p = 0.2 end
    elseif region == 2 then
        if p > 0.5 then p = 0.5 elseif p < 0.2 then p = 0.2 end
    elseif p < 0.5 then
        p = 0.5
    end
    return p
end

-- Persen bulat untuk teks, juga dikoreksi tag: fresh >= 50, stale 20-49, spoiled <= 20.
local function SpoilPercentInt(region, p)
    local pct = math.floor(p * 100 + 0.5)
    if region == 1 then
        if pct < 50 then pct = 50 end
    elseif region == 2 then
        if pct < 20 then pct = 20 elseif pct > 49 then pct = 49 end
    elseif pct > 20 then
        pct = 20
    end
    if p > 0 and pct < 1 then
        pct = 1
    end
    return pct
end

-- ===== Hitung mundur lokal teks waktu kebusukan =====
-- Persen dari game dibulatkan ke 1/62, jadi sisa waktu "dari persen" melompat per langkah (mis. 1m -> 43s -> 23s -> 0s)
-- dan tertahan di 0s beberapa detik sebelum benar-benar busuk. Solusinya: tiap pembaruan resmi disinkronkan sekali
-- (dasar waktu + batas bawah langkah), lalu angkanya dikurangi sendiri memakai GetTime(). Pembaruan tampilan
-- dijadwalkan sekali jalan tepat saat tulisannya berubah (ScheduleSpoilTimer), bukan tiap detik.
local SPOIL_STEPS = 62
WDC.ratemin = 0.1   -- batas laju busuk terukur (kali laju normal); di luar ini dianggap pengukuran salah
WDC.ratemax = 4     -- (di tabel WDC supaya tidak memakan jatah 200 variabel lokal file)

local function StopSpoilTimer(self)
    if self.cp_sptask ~= nil then
        self.cp_sptask:Cancel()
        self.cp_sptask = nil
    end
end

-- Sinkronkan dengan pembaruan resmi. Mengembalikan false bila sisa waktu tidak diketahui.
-- State hitung mundur disimpan di ITEM (item.cp_sp), bukan di tile, supaya saat tile dibuat ulang
-- (di-drag, dipindah slot) hitungannya lanjut dan tidak reset / lompat. CATATAN: saat sebuah wadah ditutup, item di dalamnya
-- dibuang dari client dan dibuat baru saat wadah dibuka lagi, jadi state di item ikut hilang. Khusus Fish Box hal ini ditambal
-- lewat WDC.fishkeep (di bawah); wadah lain belum (hitungan mereka dihitung ulang dari persen saat wadah dibuka).
-- Game memperbarui waktu busuk tiap ~10 detik, jadi persen baru datang terlambat 0-10 detik. Batas bawah hitung mundur
-- dilonggarkan sebesar ini supaya angka tidak berhenti menunggu persen berikutnya.
WDC.tickslack = 10

-- Penggeser angka: target dari perkiraan baru (persen baru / pembaruan game) TIDAK langsung dipakai, angka yang tampil
-- digeser pelan menuju target dengan pace 0.85x - 1.15x, jadi tidak pernah melompat maju atau berkedip.
-- Selisih besar (skip waktu dsb.) langsung disamakan. Pengali berubah dengan tanda yang sama (mis. tas -> peti es, sama-sama
-- positif) menskala angka seketika; berubah tanda (tas <-> Fish Box, pengali negatif) tidak diskalakan: selisihnya besar,
-- jadi angka langsung disamakan dengan target baru.
WDC.slew = function(item, target, m)
    local now = GetTime()
    local sv = item.cp_sv
    if sv == nil or now - sv.t > 30 then
        item.cp_sv = { v = target, t = now, m = m }
        return target
    end
    if sv.m ~= nil and sv.m ~= m and m ~= 0 and sv.m / m > 0 then
        sv.v = sv.v * sv.m / m
    end
    sv.m = m
    local dt = now - sv.t
    if dt <= 0 then
        return sv.v
    end
    local wet = WDC.wetrate(item)
    local err = (sv.v - dt * wet) - target
    local v
    if math.abs(err) > math.max(90, target * 0.2) then
        v = target
    else
        local adj = err / 60
        if adj > 0.15 then
            adj = 0.15
        elseif adj < -0.15 then
            adj = -0.15
        end
        v = sv.v - dt * wet * (1 + adj)
    end
    sv.v = v
    sv.t = now
    return v
end

-- Item basah (hujan): game membuat busuk 1.3x lebih cepat. Angka waktu yang tampil TIDAK diubah (supaya tidak
-- berubah-ubah saat basah/kering), tetapi hitung mundurnya berjalan 1.3x lebih cepat selama item basah.
WDC.wetrate = function(item)
    if WDC.timemode ~= 1 then
        return 1                                          -- basah hanya dihitung di mode Real
    end
    local wet = false
    local ok, w = pcall(function() return item:GetIsWet() end)
    if ok and w then
        wet = true
    else
        local rep = item.replica ~= nil and item.replica.inventoryitem or nil
        if rep ~= nil and rep.IsWet ~= nil then
            local ok2, w2 = pcall(rep.IsWet, rep)
            if ok2 and w2 then
                wet = true
            end
        end
    end
    if wet then
        local v = TUNING.PERISH_WET_MULT
        return (type(v) == "number" and v > 0) and v or 1.3
    end
    return 1
end

-- Fish Box: saat wadah ditutup, item di dalamnya DIHAPUS dari client; saat dibuka lagi item dibuat baru (tanpa catatan
-- hitungannya), sehingga hitung mundur mulai lagi dari perkiraan awal. Karena itu hitungan Fish Box juga dicatat di luar
-- item, per wadah + nomor slot, lalu dipakai lagi (dikurangi waktu yang berlalu) selama persen dan jenis itemnya sama.
WDC.fishkeep = setmetatable({}, { __mode = "k" })
WDC.fishkey = function(tile, item)
    local slot = tile ~= nil and tile.parent or nil
    local num = slot ~= nil and slot.num or nil
    local hd = WDC.holder(tile, item)
    if hd == nil or num == nil then
        return nil, nil
    end
    return hd, num
end
WDC.fishsave = function(tile, item, st)
    if st.mult == nil or st.mult >= 0 then
        return
    end
    local hd, num = WDC.fishkey(tile, item)
    if hd == nil then
        return
    end
    local box = WDC.fishkeep[hd]
    if box == nil then
        box = {}
        WDC.fishkeep[hd] = box
    end
    local e = box[num]
    if e == nil then
        e = {}
        box[num] = e
    end
    e.prefab = item.prefab
    e.pe = st.pe
    e.mult = st.mult
    e.val = st.val
    e.floor = st.floor
    e.t = st.lt
end
WDC.fishload = function(tile, item, pe, mult, now)
    local hd, num = WDC.fishkey(tile, item)
    local box = hd ~= nil and WDC.fishkeep[hd] or nil
    local e = box ~= nil and box[num] or nil
    if e ~= nil and e.prefab == item.prefab and e.pe == pe and e.mult == mult and e.val ~= nil and now - e.t < 900 then
        local val = e.val - (now - e.t)
        if val < e.floor then
            val = e.floor
        end
        return val, e.floor
    end
    return nil, nil
end

local function SpoilSync(self, item, pe)
    local rem, exact, total, mult = SpoilRemaining(item, pe, self)
    if rem == nil then
        item.cp_sp = nil
        self.cp_sp_on = false
        return false
    end
    local st = item.cp_sp
    local now = GetTime()
    if st ~= nil and st.mult ~= mult then
        if st.pe == pe and st.mult > 0 and mult > 0 then
            -- Pindah wadah / suhu berubah: LANJUTKAN hitungan yang sudah ada dengan skala baru
            -- (sisa waktu nyata = sisa waktu game / laju busuk), jangan mulai dari perkiraan kasar lagi.
            local f = st.mult / mult
            local cur = math.max(st.floor, (st.val or st.base) - (now - (st.lt or st.t0)) * (st.rate or 1) * WDC.wetrate(item))
            st.base = cur * f
            st.val = cur * f
            st.floor = st.floor * f
            st.t0 = now
            st.lt = now
            st.mult = mult
        else
            st = nil
            item.cp_sp = nil
        end
    end
    -- Persen baru dari server (st.pe ~= pe): sisa waktu persis di batas langkah. Laju hitung mundur selalu 1 detik
    -- per detik: pengaruh wadah dan suhu sudah ada di pengali (mult), jadi laju TIDAK ditebak dari selang antar persen.
    if st == nil and mult < 0 then
        local kval, kfloor = WDC.fishload(self, item, pe, mult, now)
        if kval ~= nil then
            st = { pe = pe, base = kval, val = kval, floor = kfloor, t0 = now, lt = now, rate = 1, mult = mult }
            item.cp_sp = st
        end
    end
    if st == nil or st.pe ~= pe then
        local base, floor = rem, rem
        if mult < 0 then
            -- Kesegaran pulih (Fish Box): sisa waktu sampai segar turun 1 detik tiap detik.
            if not exact and total ~= nil then
                local step = total / SPOIL_STEPS / (-mult)
                base = rem + step * SPOIL_TICK_EDGE
                floor = math.max(0, rem - step * (1 - SPOIL_TICK_EDGE) - WDC.tickslack)
            end
        elseif not exact and total ~= nil then
            -- Persen dibulatkan ke langkah 1/62. Saat persen baru datang, sisa waktu sebenarnya tepat di batas
            -- langkah (rem + TICK_EDGE x langkah), dan sebelum persen berikutnya datang ia turun selama satu langkah.
            local step = total / SPOIL_STEPS
            -- Persen baru datang telat 0-10 detik dari saat sebenarnya, jadi sisa waktu nyata bisa lebih kecil sampai
            -- 10 detik dari batas langkah: angka dikurangi 10 supaya tidak pernah lebih besar dari waktu sebenarnya.
            base = math.max(1, math.min(total, rem + step * SPOIL_TICK_EDGE) - WDC.tickslack)
            floor = math.max(0, rem - step * (1 - SPOIL_TICK_EDGE) - 2 * WDC.tickslack)
        end
        item.cp_sp = { pe = pe, base = base, floor = floor, t0 = now, rate = 1, mult = mult }
    end
    self.cp_sp_on = true
    return true
end

-- Sisa waktu saat ini (detik). Untuk item yang kesegarannya pulih (Fish Box): waktu sampai segar penuh.
local function SpoilNow(self, item)
    local comps = item.components
    local per = comps ~= nil and comps.perishable or nil
    local m = WDC.perishmult(self, item)
    local cur
    if per ~= nil and type(per.perishremainingtime) == "number" then
        local sc = WDC.hostscale(item.prefab)
        local raw = per.perishremainingtime
        local mx = m
        if mx < 0 then
            cur = ((per.perishtime or raw) - raw) * sc / (-mx)
        else
            if mx == 0 then mx = 1 end
            cur = raw * sc / mx   -- angka asli tersedia (server satu proses dengan klien)
        end
        -- Game hanya memperbarui sisa waktu tiap ~10 detik; di antaranya hitung mundur disambung 1 detik per detik.
        local now = GetTime()
        local ex = item.cp_ex
        if ex == nil then
            ex = { raw = raw, t = now - 5 }        -- kapan pembaruan terakhir tidak diketahui: anggap tengah-tengah
            item.cp_ex = ex
        elseif ex.raw ~= raw then
            ex.raw = raw
            ex.t = now
        end
        local el = now - ex.t
        if el > 12 then
            el = 12
        end
        cur = cur - el * WDC.wetrate(item)
        local loc = item.cp_loc
        if loc ~= nil then
            if raw == loc.raw then
                cur = loc.val - (now - loc.t0) * WDC.wetrate(item)
            else
                item.cp_loc = nil
            end
        end
    else
        local st = item.cp_sp
        if st == nil then
            cur = 1
        else
            local now2 = GetTime()
            local val = st.val or st.base
            local dt = now2 - (st.lt or st.t0)
            if dt > 0 then
                val = val - dt * (st.rate or 1) * WDC.wetrate(item)   -- basah: hitung mundur lebih cepat
                st.val = val
                st.lt = now2
                WDC.fishsave(self, item, st)
            end
            cur = val
            if cur < st.floor then
                cur = st.floor
            end
        end
    end
    -- Menjelang busuk (di bawah 3 menit) pakai laju suhu SAAT INI bila lebih cepat dari rata-rata halus, supaya angka
    -- tidak lebih besar dari waktu sebenarnya (summer siang). Dicampur bertahap agar tidak melompat.
    if WDC.timemode == 1 and m > 0 and cur < 180 and WDC.tfi ~= nil then
        local ms = WDC.tempmult()
        local mi = WDC.tfi
        if mi > ms and ms > 0 then
            local w = (180 - cur) / 120
            if w > 1 then
                w = 1
            end
            cur = cur * (1 - w * (1 - ms / mi))
        end
    end
    cur = WDC.slew(item, cur, m)               -- geser pelan menuju target, tanpa lompatan
    if cur < 1 then
        cur = 1                                -- jangan tampil 0s sebelum item benar-benar busuk
    end
    return cur
end

-- Berapa detik lagi sampai TULISAN berubah. nil = tidak perlu jadwal (di atas 1 hari, atau sudah di 1s).
local function SpoilNextDelay(cur, full, rate)
    if cur >= DaySeconds() or cur <= 1.0001 then
        return nil
    end
    local s = math.floor(cur + 0.5)
    local target
    if s < 60 or WDC.spoilfmt == 2 or full then
        target = s - 0.5                       -- detik berikutnya (Detailed: menit+detik berubah tiap detik)
    else
        local base = math.floor(s / 60) * 60
        target = base - 0.5                    -- "7m" -> "6m" (tanpa "+", teks hanya berubah tiap menit)
    end
    local delay = (cur - target) / ((rate ~= nil and rate > 0) and rate or 1) + 0.02
    if delay < 0.05 then
        delay = 0.05
    end
    return delay
end

-- Apakah teks waktu item ini dipaksa format penuh (menit dan detik) walau pengaturan Simple?
--   - item di Fish Box (kesegaran pulih, pengali wadah < 0), dan
--   - item yang sedang dipakai (equip).
-- tile = tile pemilik teks (dipakai untuk membaca wadahnya). Pengali dibaca langsung dari wadah tile (WDC.perishmult), BUKAN
-- dari catatan hitungan item (item.cp_sp): catatan itu bisa kosong / usang saat item baru masuk atau pindah slot, sehingga
-- format sempat salah. Pada format Detailed pengaturan ini tidak mengubah apa pun (sudah penuh).
WDC.fullfmt = function(item, tile)
    if IsEquippedItem(item) then
        return true
    end
    if item == nil then
        return false
    end
    local ok, m = pcall(WDC.perishmult, tile, item)
    return ok and type(m) == "number" and m < 0
end
-- Mode teks efektif sebuah item: 0 = mati, 1 = persen, 2 = waktu. Item di Fish Box (kesegaran pulih, pengali < 0) memakai
-- WDC.fishmode; item lain mengikuti pengaturan teks kebusukan (spoil_text). Teks kebusukan = Off tetap mematikan semuanya.
-- WDC.fishmode membaca opsi "FishBoxText", tetapi opsi itu TIDAK ada di modinfo.lua (rencana yang tidak jadi), jadi nilainya
-- selalu bawaan 2 (hitung mundur). Kalau suatu saat opsinya ditambahkan di modinfo.lua, 1 = persen, 2 = hitung mundur.
WDC.fishmode = SpoilOpt("FishBoxText", 2, 1, 2)
WDC.tmode = function(tile, item)
    if spoil_text == 0 then
        return 0
    end
    if item ~= nil then
        local ok, m = pcall(WDC.perishmult, tile, item)
        if ok and type(m) == "number" and m < 0 then
            return WDC.fishmode
        end
    end
    return spoil_text
end

local function SpoilTextString(self, item, region, pe, p)
    if WDC.tmode(self, item) == 2 and SpoilSync(self, item, pe) then
        return SpoilFormatTime(SpoilNow(self, item), WDC.fullfmt(item, self))
    end
    return SpoilPercentInt(region, p) .. "%"
end

-- Segmen warna dan warna akhir. region dari tag, pe = persen efektif.
local function SpoilColour(region, pe, raw)
    local list = SPOIL_REGIONS[region]
    local seg = list[#list]
    for i = 1, #list do
        if pe >= list[i].lower then
            seg = list[i]
            break
        end
    end

    local t = (pe - seg.lower) / (seg.upper - seg.lower)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end

    local hi, lo = seg.hi, seg.lo
    local r = SpoilMix(lo[1], hi[1], t) / 255
    local g = SpoilMix(lo[2], hi[2], t) / 255
    local b = SpoilMix(lo[3], hi[3], t) / 255

    -- lembutkan ke warna perkamen (sama dengan durability). Colour Brightness TIDAK berlaku di sini.
    -- raw = true (gaya Frame): pakai warna tema apa adanya, tanpa pelembutan.
    if not raw then
        r = r * (1 - SOFTEN) + TAN[1] * SOFTEN
        g = g * (1 - SOFTEN) + TAN[2] * SOFTEN
        b = b * (1 - SOFTEN) + TAN[3] * SOFTEN
    end
    return seg.idx, r, g, b
end

-- Sembunyikan meter hijau bawaan (latar slot dan animasi meter).
local function HideVanillaMeter(self)
    if self.bg ~= nil then
        self.bg:Hide()
    end
    if self.spoilage ~= nil then
        self.spoilage:Hide()
    end
end

local ResumeSpoilText   -- diisi setelah FireSpoilTimer (saling memanggil)

local function SetSpoilShown(self, shown)
    if shown and (self.dragging or self.cp_spoildrag) then
        shown = false    -- item sedang di-drag: hanya ikon yang ikut terbawa, latar dan teks tidak
    end
    self.cp_spoilshown = shown and true or false
    if not shown then
        StopSpoilTimer(self)
    end
    local parts = self.cp_parts
    if parts ~= nil then
        for i = 1, #parts do
            local pt = parts[i]
            if shown and not pt.cp_off then
                pt:Show()
            else
                pt:Hide()
            end
        end
    end
    if self.cp_txt ~= nil then
        if shown and self.cp_txtwant then
            self.cp_txt:Show()
        else
            self.cp_txt:Hide()
        end
    end
    if self.cp_strike ~= nil then
        if shown and self.cp_txtwant and self.cp_txtglow then
            self.cp_strike:Show()
        else
            self.cp_strike:Hide()
        end
    end
    WDC.icon_apply(self, shown)
    -- Dulu hitung mundur mati selamanya setelah widget disembunyikan lalu ditampilkan lagi. Sekarang lanjut.
    if shown and ResumeSpoilText ~= nil then
        ResumeSpoilText(self)
    end
end
local function MakeSpoilImage(parent)
    local ok, img = pcall(Image, "images/cp_bar.xml", "white.tex")
    if not ok or img == nil then
        return nil
    end
    img = parent:AddChild(img)
    img:SetClickable(false)
    return img
end
-- Buat widget warna (sekali per tile, sesuai Fill Style).
local function EnsureSpoilParts(self)
    if self.cp_parts ~= nil then
        return true
    end
    if spoilfailed then
        return false
    end

    local w, h = 64, 64
    if self.image ~= nil and self.image.GetSize ~= nil then
        local okk, pw, ph = pcall(self.image.GetSize, self.image)
        if okk and type(pw) == "number" and pw > 0 and type(ph) == "number" and ph > 0 then
            w, h = pw, ph
        end
    end
    self.cp_w = w
    self.cp_h = h

    local front = self.image or self
    local parts = {}

    if spoil_style == 3 then
        -- Frame: bingkai polos 4 sisi, tebal rata, menyambung penuh (tanpa bagian menggembung).
        -- Duduk di dalam bingkai bawaan game. Hanya 4 gambar per tile (hemat RAM).
        local tb = SPOIL_FRAME_BASE
        local ins = SPOIL_FRAME_INSET
        local function add(wd, ht, x, y)
            local img = MakeSpoilImage(self)
            if img == nil then
                spoilfailed = true
                return
            end
            img:SetSize(wd, ht)
            img:SetPosition(x, y, 0)
            parts[#parts + 1] = img
        end
        local fw, fh = w - 2 * ins, h - 2 * ins
        local ex, ey = fw / 2, fh / 2
        add(fw, tb, 0, ey - tb / 2)                -- atas
        add(fw, tb, 0, -ey + tb / 2)               -- bawah
        add(tb, fh - 2 * tb, -ex + tb / 2, 0)      -- kiri
        add(tb, fh - 2 * tb, ex - tb / 2, 0)       -- kanan
    else
        -- Full Slot / Level: isian di paling belakang; Level menambah permukaan bergradasi di depan ikon
        local back = MakeSpoilImage(self)
        if back == nil then
            spoilfailed = true
        else
            back:MoveToBack()
            back:SetSize(w, h)
            self.cp_back = back
            parts[#parts + 1] = back
        end
        if spoil_style == 2 and not spoilfailed then
            local strips = {}
            for i = 1, #SPOIL_GLOW do
                local s = MakeSpoilImage(front)
                if s == nil then
                    spoilfailed = true
                    break
                end
                strips[i] = s
                parts[#parts + 1] = s
            end
            self.cp_strips = strips
        end
    end

    if spoilfailed then
        print("[Item Status Display] gambar warna kebusukan gagal dimuat, fitur dimatikan.")
        for i = 1, #parts do
            parts[i]:Kill()
        end
        self.cp_back = nil
        self.cp_strips = nil
        self.cp_meta = nil
        return false
    end

    self.cp_parts = parts
    return true
end

-- Teks di pojok kanan bawah slot (di dalam bingkai slot, tidak menyentuh tepinya).
local function EnsureSpoilText(self)
    if self.cp_txt ~= nil then
        return true
    end
    if spoiltextfailed or SpoilText == nil then
        return false
    end

    local ok, txt = pcall(function()
        local rh = SPOIL_TXT_SIZE + 4
        local t = self:AddChild(SpoilText(NUMBERFONT, SPOIL_TXT_SIZE))
        t:SetClickable(false)
        t:SetRegionSize(self.cp_w, rh)
        t:SetHAlign(ANCHOR_RIGHT)
        -- tepi kanan wilayah = tepi kanan slot - INSET_X, tepi bawah wilayah = tepi bawah slot + INSET_Y
        t:SetPosition(-SPOIL_TXT_INSET_X, -self.cp_h / 2 + SPOIL_TXT_INSET_Y + rh / 2, 0)
        if spoil_tcolour == 1 then
            t:SetColour(1, 1, 1, 1)
        end
        return t
    end)
    if not ok or txt == nil then
        spoiltextfailed = true
        print("[Item Status Display] teks kebusukan gagal dibuat, teks dimatikan.")
        return false
    end

    self.cp_txt = txt
    self.cp_txtsize = SPOIL_TXT_SIZE
    return true
end

-- Gambar ulang warna (dipanggil hanya saat persen/segmen berubah). pe = persen efektif.
local function PaintSpoil(self, pe, r, g, b, glow)
    local a = spoil_alpha

    if spoil_style == 3 then
        -- Frame: warna persis tema dan selalu tidak transparan (Fill Opacity tidak berlaku di gaya Frame), supaya
        -- warna biru bingkai basah di belakangnya tidak tembus dan mengubah warna bingkai
        for i = 1, #self.cp_parts do
            local pt = self.cp_parts[i]
            if pt ~= self.cp_back then
                pt:SetTint(r, g, b, 1)
            end
        end
        -- item dijeda (fulllighter / beku): gaya Frame tidak punya latar penuh
        -- supaya tampil / hilang bersama bingkai); selesai fulllighter: latar disembunyikan lagi
        if glow then
            if self.cp_back == nil then
                local back = MakeSpoilImage(self)
                if back ~= nil then
                    back:MoveToBack()
                    back:SetSize(self.cp_w, self.cp_h)
                    self.cp_back = back
                    self.cp_parts[#self.cp_parts + 1] = back
                end
            end
            if self.cp_back ~= nil then
                self.cp_back:SetSize(self.cp_w, self.cp_h)
                self.cp_back:SetPosition(0, 0, 0)
                self.cp_back:SetTint(r, g, b, a)
                self.cp_back.cp_off = false
            end
        elseif self.cp_back ~= nil then
            self.cp_back.cp_off = true
            self.cp_back:Hide()
        end
    else
        self.cp_back:SetTint(r, g, b, a)
        if glow then
            -- item dijeda (fulllighter / beku): latar penuh satu warna (seperti Full Slot)
            self.cp_back:SetSize(self.cp_w, self.cp_h)
            self.cp_back:SetPosition(0, 0, 0)
            if self.cp_strips ~= nil then
                for i = 1, #self.cp_strips do
                    self.cp_strips[i].cp_off = true
                    self.cp_strips[i]:Hide()
                end
            end
        elseif spoil_style == 2 and self.cp_strips ~= nil then
            -- Level: tinggi isian mengikuti persen, rata bawah. Permukaan = strip yang makin pudar ke bawah.
            local w, h = self.cp_w, self.cp_h
            local hf = math.max(4, h * pe)
            self.cp_back:SetSize(w, hf)
            self.cp_back:SetPosition(0, (hf - h) / 2, 0)

            local scale = 0.6 + 0.4 * a  -- alpha permukaan hanya sedikit ikut Fill Opacity (60% = 0.84, 100% = 1)
            local off = 0
            local floory = -h / 2
            for i = 1, #SPOIL_GLOW do
                local def = SPOIL_GLOW[i]
                local s = self.cp_strips[i]
                local stop = floory + hf - off
                local sbot = math.max(floory, stop - def[1])
                local sh = stop - sbot
                if sh < 0.5 then
                    s.cp_off = true
                    s:Hide()
                else
                    s.cp_off = false
                    s:SetSize(w, sh)
                    s:SetPosition(0, (stop + sbot) / 2, 0)
                    s:SetTint(SpoilMix(r, 1, def[2]), SpoilMix(g, 1, def[2]), SpoilMix(b, 1, def[2]), math.min(1, def[3] * scale))
                end
                off = off + def[1]
            end
        end
    end
end

-- Tulis teks + ukuran huruf. Tidak melakukan apa-apa bila teksnya sama dengan yang sedang tampil.
local function SetSpoilTextString(self, str)
    -- angka waktu yang sedang tampil di tile ini (nil bila teks persen); WDC.pausehold menahan angka ini saat item dijeda
    if string.find(str, "%", 1, true) then
        self.cp_lastsec = nil
        self.cp_lasth = nil
    else
        self.cp_lastsec = WDC.lastsec
        self.cp_lasth = WDC.holder(self, self.item) or false      -- wadah tempat angka ini tampil (false = di tanah)
    end
    if str == self.cp_txtstr then
        return
    end
    self.cp_txtstr = str
    self.cp_txt:SetString(str)
    local size = SPOIL_TXT_SIZE
    if #str >= 7 then
        size = math.floor(SPOIL_TXT_SIZE_SMALL * 0.8 + 0.5)   -- mis. 2.67Cent
    elseif #str >= 5 then
        size = SPOIL_TXT_SIZE_SMALL
    end
    if size ~= self.cp_txtsize then
        self.cp_txtsize = size
        self.cp_txt:SetSize(size)
    end
end

-- Jadwalkan pembaruan teks waktu BERIKUTNYA tepat saat tulisannya akan berubah (sekali jalan, bukan tiap detik):
-- menit ("7m") hanya berubah saat menitnya turun (Detailed: tiap detik), detik hanya saat sisa waktu < 1 menit. Di atas 1 hari
-- (hari desimal) tidak ada jadwal; teks berubah lewat pembaruan persen dari game.
local FireSpoilTimer   -- dideklarasikan dulu karena saling memanggil dengan ScheduleSpoilTimer

local function ScheduleSpoilTimer(self, item)
    StopSpoilTimer(self)
    if WDC.tmode(self, item) ~= 2 or not self.cp_sp_on or self.inst == nil then
        return
    end
    local delay = SpoilNextDelay(SpoilNow(self, item), WDC.fullfmt(item, self), (item.cp_sp ~= nil and item.cp_sp.rate or 1) * WDC.wetrate(item))
    if delay == nil then
        return
    end
    local ok, task = pcall(function()
        return self.inst:DoTaskInTime(delay, function()
            self.cp_sptask = nil
            FireSpoilTimer(self, item)
        end)
    end)
    if ok then
        self.cp_sptask = task
    end
end

FireSpoilTimer = function(self, item)
    if self.cp_txt == nil or not self.cp_txtwant or not self.cp_spoilshown or not self.cp_sp_on
        or item == nil or not item:IsValid() then
        return
    end
    SetSpoilTextString(self, SpoilFormatTime(SpoilNow(self, item), WDC.fullfmt(item, self)))
    ScheduleSpoilTimer(self, item)
end

-- Lanjutkan hitung mundur setelah widget ditampilkan lagi (mis. setelah di-drag / ShowSpoilage).
ResumeSpoilText = function(self)
    local item = self.item
    if WDC.tmode(self, item) ~= 2 or self.cp_txt == nil or not self.cp_txtwant or not self.cp_sp_on
        or item == nil or not item:IsValid() then
        return
    end
    SetSpoilTextString(self, SpoilFormatTime(SpoilNow(self, item), WDC.fullfmt(item, self)))
    ScheduleSpoilTimer(self, item)
end

-- ============================================================================================================
-- MODUL PENGERINGAN (Drying Rack): hitung mundur di tile item rack, sisi CLIENT saja
-- ============================================================================================================
-- Titik masuk: UpdateSpoilText -> WDC.DryApply(tile, item). Modul harus tetap di antara ResumeSpoilText dan UpdateSpoilText.
-- Memakai local yang didefinisikan SEBELUM modul ini: EnsureSpoilText, SetSpoilTextString, SpoilFormatTime, StopSpoilTimer,
-- SpoilNextDelay, WDC.holder, WDC.ico_on, WDC.icon_set. JANGAN tambah local tingkat atas (batas 200): semua state/fungsi = field WDC.
--
-- PRINSIP: sisa waktu kering (dryingrack.dryinginfo) hanya ada di server dan tidak direplikasi, jadi client MENGESTIMASI:
-- catat saat item pertama terlihat di slot, lalu tambah "jam kering" (berhenti saat hujan tanpa tag rainimmunity pada wadah;
-- rack Woby: hanya saat Woby besar). Alur: DryApply -> dryshow -> dryget (penjaga + pembersihan catatan) -> drycalc (hitung).
-- drynote (item di luar rack) membawa kemajuan; drywatch melupakannya bila item jatuh atau tumpukan berubah.
--
-- ATURAN GAME YANG DITIRU (dryingrack.lua): waktu = konstanta TUNING.DRY_* tanpa pengali; hanya hujan yang menjeda (bukan musim/basah);
-- item diambil lalu dimasukkan lagi lanjut dengan min(max(10,sisa),total); dilupakan bila dijatuhkan atau stacksize berubah;
-- Woby: wadah = entitas "woby_rack_container" (berganti tiap Woby ganti wujud, catatan di WDC.wtab), hanya wobybig yang mengeringkan.
--
-- STATE: rack.cp_drys[slot]={prefab,prog,la,ld,imm,rn}; item.cp_dryref/cp_dryst/cp_dryout; WDC.dc = jam (acc/dry; accb/dryb khusus Woby besar).
-- WDC.dpers[rackkey][slot]={p,g,w} = isi file simpan; p diawali "~" = batu nisan (item sudah keluar/selesai); w=-1 = waktu tidak bertambah.
-- FILE SIMPAN: itemstatusdisplay_dry_<ID sesi>, baris "rackkey|slot|prefab|kemajuan|jamdunia" dan "J|dari|ke" (lompatan jam dunia), "R|dari|ke" (rentang hujan). rackkey: prefab:x*10:z*10 (darat),
-- prefab:kapal:ox:oz (di kapal, relatif ke kapal), woby_rack_container:0:0. Waktu offline = JAM DUNIA (cycles+time), bukan jam HP.
-- Dunia dimuat dari save lebih lama (aplikasi ditutup paksa): WDC.dtravel memundurkan catatan (log DRY-ULANG).
--
-- LOG: WDC.dryloglevel 0=hanya DRY-ERR*, 1=normal, 2=semua (DRY-SIMPAN/DRY-STATE berisik). Tag penting: DRY-LOAD/SEED/CARI (muat/pakai catatan),
-- DRY-BAWA/PAKAI-BAWAAN/JATUH/BARU (kemajuan bawaan), DRY-ULANG (pemulihan), DRY-LOMPAT (jam dunia melompat), DRY-ERR-SIMPAN/-PANTAU (error yang tadinya diam-diam).
-- TAMBAH ITEM: masukkan prefab ke WDC.drykeys (cari SetDryTime di prefab game); sayur dari VEGGIES otomatis.
-- BATASAN: item sudah di rack sebelum pernah terlihat = sisa terlalu panjang; klik-langsung tanpa buka rack tak terdeteksi;
-- lompat jam dunia (TMI ganti fase hari) dicatat (WDC.dryjump) dan tidak dihitung sebagai waktu kering (WDC.dsimspan; asumsi: server tidak mengeringkan saat lompatan);
-- hujan saat offline/pemulihan save lama dikecualikan dari waktu kering (WDC.dsimdry) dengan asumsi rack tidak kebal hujan saat itu;
-- >1 Woby bisa tertukar; kebal hujan hanya dibaca saat tile terlihat / tiap 30 detik.
-- ============================================================================================================

-- ---------- Pengaturan ----------
WDC.dryloglevel = (WDC.logmode == 3) and 2 or 0   -- mengikuti pengaturan modinfo "Debug Log": Drying Rack = semua log, selain itu hanya error
-- Warna teks hitung mundur rack (opsi modinfo "Drying Timer" dan "Drying Timer: Rain Pause"); nilai 0-1.
-- Drying Timer: 0 = Off (lihat WDC.dryon), 1 White, 2 Orange, 3 Yellow, 4 Violet.  Rain Pause: 1 Light Blue, 2 Aqua, 3 Grey.
WDC.dryruncols = { { 1, 1, 1 }, { 1, 0.82, 0.45 }, { 1, 0.95, 0.35 }, { 0.80, 0.66, 1 } }
WDC.drypausecols = { { 0.62, 0.78, 0.95 }, { 0.55, 0.90, 0.95 }, { 0.74, 0.74, 0.78 } }
WDC.drycol = {
    run = WDC.dryruncols[GMCD("DryingTimer")] or WDC.dryruncols[3],
    pause = WDC.drypausecols[GMCD("DryingTimerPause")] or WDC.drypausecols[1],
}
WDC.dryret = 3000

-- Log: satu pintu supaya mudah disenyapkan. tag diawali "DRY-".
WDC.dlog = function(tag, text)
    local lvl = WDC.dryloglevel
    if lvl >= 2 or tag:sub(1, 7) == "DRY-ERR" or (lvl >= 1 and tag ~= "DRY-SIMPAN" and tag ~= "DRY-STATE") then
        print("[Item Status Display] " .. tag .. " " .. text)
    end
end

-- ---------- Data tetap ----------
-- Waktu kering per item (nama konstanta TUNING, dibaca saat dipakai). Sumber: file prefab asli game.
WDC.drykeys = {
    meat = "DRY_MED", batwing = "DRY_MED", batnose = "DRY_MED",
    monstermeat = "DRY_FAST", smallmeat = "DRY_FAST", drumstick = "DRY_FAST",
    fishmeat = "DRY_FAST", humanmeat = "DRY_FAST", froglegs = "DRY_FAST",
    fish = "DRY_FAST", eel = "DRY_FAST",
    foliage = "DRY_FAST", petals = "DRY_FAST", petals_evil = "DRY_FAST", firenettles = "DRY_FAST",
    succulent_picked = "DRY_FAST", tillweed = "DRY_FAST", forgetmelots = "DRY_FAST",
    moon_tree_blossom = "DRY_FAST",
    fishmeat_small = "DRY_VERYFAST",
}
WDC.dryracks = { meatrack = true, meatrack_hermit = true, meatrack_hermit_multi = true, woby_rack_container = true }

-- Waktu kering total (detik) untuk item (tabel mana pun yang punya field prefab). nil = tidak diketahui.
WDC.drytotal = function(item)
    local key = WDC.drykeys[item.prefab]
    if key ~= nil then
        local v = TUNING[key]
        return type(v) == "number" and v or nil
    end
    -- kelp dan sayur lain: waktu kering dari tabel VEGGIES milik game
    local okv, veg = pcall(function() return rawget(_G, "VEGGIES") end)
    if okv and type(veg) == "table" then
        local e = veg[item.prefab]
        if type(e) == "table" and type(e.dryable) == "table" and type(e.dryable.time) == "number" then
            return e.dryable.time
        end
    end
    return nil
end

-- ---------- State ----------
WDC.dc = { acc = 0, dry = 0, accb = 0, dryb = 0, last = nil, rain = false, world = nil, big = nil, watched = false }
WDC.dracks = setmetatable({}, { __mode = "k" })   -- rack yang sedang dipantau (kunci lemah)
WDC.dpers = {}                                    -- data tersimpan: rackkey -> slot -> { p, g, w }
WDC.djumps = {}                                   -- lompatan jam dunia { dari, ke, p } (ganti fase hari dll); di file = baris "J|dari|ke"
WDC.drains = {}                                   -- rentang hujan { s, e, p } dalam jam dunia (e = nil: masih hujan); di file = "R|dari|ke"

-- ---------- Jam ----------
WDC.dryrain = function()
    local st = TheWorld ~= nil and TheWorld.state or nil
    return (st ~= nil and (st.israining or st.isacidraining)) and true or false
end

-- Tambahkan selang waktu sejak pembacaan terakhir ke semua jam, memakai status LAMA (hujan, ukuran Woby).
-- Juga dipanggil oleh pemantau perubahan israining / isacidraining dan oleh WDC.wobyset.
WDC.dryflush = function()
    local d = WDC.dc
    local now = GetTime()
    if d.last ~= nil then
        local dt = now - d.last
        if dt > 0 then
            local bdt = (d.big ~= false) and dt or 0       -- d.big nil = belum diketahui, dianggap besar
            d.acc = d.acc + dt
            d.accb = (d.accb or 0) + bdt
            if not d.rain then
                d.dry = d.dry + dt
                d.dryb = (d.dryb or 0) + bdt
            end
        end
    end
    d.last = now
    d.rain = WDC.dryrain()
    WDC.dryrainlog()
end

-- Jam dunia game (detik). Dipakai untuk menghitung selisih waktu antar sesi.
WDC.dryworld = function()
    local st = TheWorld ~= nil and TheWorld.state or nil
    if st ~= nil and type(st.cycles) == "number" and type(st.time) == "number" then
        return (st.cycles + st.time) * (TUNING.TOTAL_DAY_TIME or 480)
    end
    return nil
end

-- ---------- Pengenal rack antar sesi ----------
WDC.drykey = function(rack)
    if rack.prefab == "woby_rack_container" then
        return "woby_rack_container:0:0"      -- Woby berjalan: posisi tidak boleh dipakai sebagai pengenal
    end
    local ok, x, y, z = pcall(function() return rack.Transform:GetWorldPosition() end)
    if not ok or type(x) ~= "number" or type(z) ~= "number" then
        return nil
    end
    -- Rack di atas kapal: pakai posisi relatif terhadap kapal (kapal bisa berpindah antar sesi)
    local plat = nil
    if rack.GetCurrentPlatform ~= nil then
        pcall(function()
            plat = rack:GetCurrentPlatform()
            if plat ~= nil and plat.prefab == nil and plat.GetGUID ~= nil then
                plat = Ents[plat:GetGUID()]
            end
        end)
    elseif not WDC.dryplatwarn then
        WDC.dryplatwarn = true
        WDC.dlog("DRY-KAPAL", "GetCurrentPlatform tidak tersedia di rack")
    end
    if plat ~= nil and plat.Transform ~= nil then
        local okp, px, py, pz = pcall(function() return plat.Transform:GetWorldPosition() end)
        if okp and type(px) == "number" and type(pz) == "number" then
            local ox = math.floor((x - px) * 2 + 0.5)
            local oz = math.floor((z - pz) * 2 + 0.5)
            if not WDC.dryplatlog then
                WDC.dryplatlog = true
                WDC.dlog("DRY-KAPAL", "rack di atas " .. tostring(plat.prefab)
                    .. " offset=" .. tostring(ox) .. "," .. tostring(oz))
            end
            return string.format("%s:%s:%d:%d", tostring(rack.prefab), tostring(plat.prefab), ox, oz)
        end
    end
    return string.format("%s:%d:%d", tostring(rack.prefab), math.floor(x * 10 + 0.5), math.floor(z * 10 + 0.5))
end

-- ---------- Catatan kemajuan per slot ----------
-- Tabel catatan: rack Woby memakai satu tabel bersama (wadahnya berganti entitas tiap Woby berubah wujud).
WDC.drytab = function(holder)
    if holder.prefab == "woby_rack_container" then
        if WDC.wtabworld ~= TheWorld then
            WDC.wtab = {}
            WDC.wtabworld = TheWorld
        end
        return WDC.wtab
    end
    local tab = holder.cp_drys
    if tab == nil then
        tab = {}
        holder.cp_drys = tab
    end
    return tab
end

-- Item keluar dari rack / selesai: simpan "batu nisan" (bukan hapus) supaya bisa dipulihkan bila dunia dimuat
-- ulang dari save lama. Rack Woby tidak memakai batu nisan.
WDC.dryforget = function(rack, key)
    local tab = WDC.drytab(rack)
    local st = tab[key]
    tab[key] = nil
    local rk = WDC.drykey(rack)
    if rk == nil then
        return
    end
    local t = WDC.dpers[rk]
    local wn = WDC.dryworld()
    if st ~= nil and wn ~= nil and wn > 0 and rack.prefab ~= "woby_rack_container" then
        if t == nil then
            t = {}
            WDC.dpers[rk] = t
        end
        t[key] = { p = "~" .. tostring(st.prefab), g = st.prog, w = wn }
    elseif t ~= nil then
        t[key] = nil
    end
end

-- ---------- Inisialisasi per dunia, muat file simpan ----------
WDC.dryinit = function()
    local d = WDC.dc
    if TheWorld == nil then
        return
    end
    local world = TheWorld
    if d.world ~= world then
        d.world = world
        d.acc, d.dry, d.last = 0, 0, nil
        d.rain = WDC.dryrain()
        d.watched = false
        WDC.dpers = {}
        WDC.djumps = {}
        WDC.drains = {}
        WDC.dloaded = false
        WDC.dlast = ""
        WDC.dsch = nil
        WDC.djw, WDC.djt, WDC.djinit = nil, nil, GetTime()   -- dasar deteksi lompatan jam dunia (lihat WDC.dryjump)
        local a, b = nil, nil
        pcall(function() a = TheNet:GetSessionIdentifier() end)
        pcall(function() b = world.meta.session_identifier end)
        local sid = a
        if type(sid) ~= "string" or sid == "" then
            sid = b
        end
        if type(sid) ~= "string" or sid == "" then
            pcall(function() sid = TheNet:GetServerName() end)
        end
        if type(sid) ~= "string" or sid == "" then
            sid = "default"
        end
        local file = "itemstatusdisplay_dry_" .. (sid:gsub("[^%w_%-]", "_"))
        WDC.dfile = file
        WDC.dlog("DRY-FILE", file)
        WDC.dlog("DRY-ID", "sesi=" .. tostring(a) .. " meta=" .. tostring(b) .. " file=" .. tostring(file)
            .. " wn=" .. tostring(WDC.dryworld()))
        pcall(function()
            TheSim:GetPersistentString(file, function(success, str)
                if WDC.dc.world ~= world then
                    return
                end
                local n = 0
                if success and type(str) == "string" then
                    for line in str:gmatch("[^\n]+") do
                        local ja, jb = line:match("^J|([^|]+)|([^|]+)$")
                        if ja ~= nil then
                            ja = tonumber(ja)
                            jb = tonumber(jb)
                            if ja ~= nil and jb ~= nil then
                                WDC.djumps[#WDC.djumps + 1] = { ja, jb, true }    -- true = berasal dari file (sesi lama)
                            end
                        elseif line:match("^R|") then
                            local ra, rb = line:match("^R|([^|]+)|([^|]+)$")
                            ra = tonumber(ra)
                            rb = tonumber(rb)
                            if ra ~= nil and rb ~= nil then
                                WDC.drains[#WDC.drains + 1] = { s = ra, e = rb, p = true }
                            end
                        else
                            local rk, sk, p, g, w = line:match("^(.-)|(.-)|(.-)|(.-)|(.-)$")
                            g = tonumber(g)
                            w = tonumber(w)
                            if rk ~= nil and sk ~= nil and p ~= nil and g ~= nil and w ~= nil then
                                local t = WDC.dpers[rk]
                                if t == nil then
                                    t = {}
                                    WDC.dpers[rk] = t
                                end
                                t[tonumber(sk) or sk] = { p = p, g = g, w = w }
                                n = n + 1
                            end
                        end
                    end
                    WDC.dlast = str
                end
                WDC.dloaded = true
                WDC.dlog("DRY-LOAD", "entri=" .. tostring(n))
            end)
        end)
        world:DoPeriodicTask(30, function() pcall(WDC.drysave) end)
        world:DoPeriodicTask(2, function() pcall(WDC.dryjump) end)
    end
    if not d.watched then
        local ok = pcall(function()
            world:WatchWorldState("israining", WDC.dryflush)
            world:WatchWorldState("isacidraining", WDC.dryflush)
        end)
        if ok then
            d.watched = true
            WDC.dlog("DRY-HUJAN", "pantau hujan untuk pengeringan: aktif")
        end
    end
end

-- Jam kering: dipanggil tiap pembacaan. Mengembalikan acc, dry (semua rack) dan accb, dryb (rack Woby, hanya saat Woby besar).
WDC.dryclock = function()
    WDC.dryinit()
    local d = WDC.dc
    WDC.dryflush()
    return d.acc, d.dry, d.accb or 0, d.dryb or 0
end

-- Muat data tersimpan sedini mungkin (sebelum rack pertama kali dibuka).
if WDC.simpostinit ~= nil then
    WDC.simpostinit(function()
        pcall(WDC.dryinit)
        if TheWorld ~= nil then
            TheWorld:DoTaskInTime(1, function() pcall(WDC.dryinit) end)
        end
    end)
end

-- ---------- Woby ----------
-- Ukuran Woby berubah (dicatat tepat saat Woby besar/kecil muncul di dunia, tanpa perlu membuka rack).
WDC.wobyset = function(kind)
    WDC.dryflush()                          -- hitung dulu selang waktu lama dengan status lama
    WDC.dc.big = (kind == "big")
    WDC.dryschedule()
    WDC.dlog("DRY-WOBY", "ukuran=" .. tostring(kind))
end

if WDC.prefabpostinit ~= nil then
    WDC.prefabpostinit("wobybig", function(inst) pcall(WDC.wobyset, "big") end)
    WDC.prefabpostinit("wobysmall", function(inst) pcall(WDC.wobyset, "small") end)
end

-- ---------- Simpan / pulihkan ----------
-- Jadwalkan simpan cepat (3 detik) setelah ada item baru, supaya keluar game segera pun tidak hilang.
WDC.dryschedule = function()
    if WDC.dsch ~= nil or TheWorld == nil then
        return
    end
    WDC.dsch = TheWorld:DoTaskInTime(3, function()
        WDC.dsch = nil
        pcall(WDC.drysave)
    end)
end

-- Catat rentang hujan dalam jam dunia (dipanggil dari WDC.dryflush, yaitu tiap perubahan hujan dan tiap pembacaan).
-- Dipakai untuk waktu offline dan pemulihan save lama, karena saat hujan server menjeda pengeringan.
WDC.dryrainlog = function()
    local wn = WDC.dryworld()
    if wn == nil or wn <= 0 then
        return
    end
    local rl = WDC.drains
    local last = rl[#rl]
    if WDC.dc.rain then
        if last == nil or last.e ~= nil then
            rl[#rl + 1] = { s = wn }                       -- hujan mulai
        end
    elseif last ~= nil and last.e == nil then
        last.e = wn                                        -- hujan berhenti
    end
    while #rl > 60 do
        table.remove(rl, 1)
    end
end

-- Detik SIMULASI aktif di antara dua jam dunia a <= b: selisih b - a dikurangi gabungan (tanpa tumpang tindih) rentang
-- yang tidak mengeringkan: lompatan jam dunia (WDC.djumps) dan, bila rain = true, hujan (WDC.drains).
-- onlyp = true: hanya catatan dari file (sesi lama); dipakai untuk pemulihan save lama (garis waktu yang hilang).
WDC.dsimdry = function(a, b, rain, onlyp)
    local span = b - a
    if span <= 0 then
        return 0
    end
    local iv = {}
    for _, jm in ipairs(WDC.djumps) do
        if not onlyp or jm[3] then
            local lo = math.max(jm[1], a)
            local hi = math.min(jm[2], b)
            if hi > lo then
                iv[#iv + 1] = { lo, hi }
            end
        end
    end
    if rain then
        local nowwn = WDC.dryworld() or b
        for _, r in ipairs(WDC.drains) do
            if not onlyp or r.p then
                local lo = math.max(r.s, a)
                local hi = math.min(r.e or nowwn, b)
                if hi > lo then
                    iv[#iv + 1] = { lo, hi }
                end
            end
        end
    end
    if #iv == 0 then
        return span
    end
    table.sort(iv, function(x, y) return x[1] < y[1] end)
    local cov = 0
    local cs, ce = iv[1][1], iv[1][2]
    for k = 2, #iv do
        local x = iv[k]
        if x[1] <= ce then
            if x[2] > ce then
                ce = x[2]
            end
        else
            cov = cov + (ce - cs)
            cs, ce = x[1], x[2]
        end
    end
    cov = cov + (ce - cs)
    local res = span - cov
    return res > 0 and res or 0
end

-- Versi tanpa hujan (hanya lompatan jam dunia).
WDC.dsimspan = function(a, b)
    return WDC.dsimdry(a, b, false, false)
end

-- Deteksi lompatan jam dunia (mis. TMI: ganti fase hari). Jam dunia (cycles+time) maju jauh lebih besar daripada waktu
-- simulasi (GetTime), tetapi server TIDAK mengeringkan item selama lompatan. Rentang yang dilompati { dari, ke } dicatat
-- di WDC.djumps (disimpan di file) lalu WDC.dsimspan mengecualikannya dari semua perhitungan selisih jam dunia.
-- Catatan tetap memakai jam dunia mentah (w), jadi tetap benar juga bila dunia kemudian dimuat dari save lebih lama.
-- Lalu simpan segera. Catatan hidup (rack yang terlihat) tidak terpengaruh karena memakai jam GetTime.
WDC.dryjump = function()
    WDC.dryflush()                          -- juga memperbarui catatan hujan segera setelah jam dunia siap
    local wn = WDC.dryworld()
    if wn == nil or wn <= 0 then
        return
    end
    local now = GetTime()
    local lw, lt = WDC.djw, WDC.djt
    WDC.djw, WDC.djt = wn, now
    if lw == nil or lw <= 0 or now - (WDC.djinit or now) < 15 then
        return                              -- dasar belum ada / jam dunia baru tersinkron (cycles bisa melompat saat masuk)
    end
    local jump = (wn - lw) - (now - lt)
    if jump > 20 then
        local jl = WDC.djumps
        jl[#jl + 1] = { lw + (now - lt), wn }
        while #jl > 30 do
            table.remove(jl, 1)
        end
        WDC.dlog("DRY-LOMPAT", string.format("jam dunia melompat %.0f detik (%.0f -> %.0f)", jump, lw + (now - lt), wn))
        pcall(WDC.drysave)
    end
end

-- Pemulihan: bila ada catatan "dari masa depan" (jam dunia sekarang lebih kecil = dunia dimuat dari save lebih lama),
-- mundurkan kemajuannya sebesar selisih. Catatan yang jadi negatif berarti item belum ada di dunia versi lama: dibuang.
WDC.dtravel = function()
    if WDC.dtravelworld == TheWorld or not WDC.dloaded then
        return
    end
    local wn = WDC.dryworld()
    if wn == nil or wn <= 0 then
        return                              -- jam dunia belum siap
    end
    WDC.dtravelworld = TheWorld
    local n, del, tot = 0, 0, 0
    for rk, slots in pairs(WDC.dpers) do
        for key, pe in pairs(slots) do
            tot = tot + 1
            if pe.w > wn + 2 then
                -- detik pengeringan yang "hilang" di garis waktu lama: tanpa lompatan fase dan tanpa hujan (server menjeda saat hujan)
                local g = pe.g - WDC.dsimdry(wn, pe.w, true, true)
                if g >= 0 then
                    local p = pe.p
                    if p:sub(1, 1) == "~" then
                        p = p:sub(2)
                    end
                    pe.p = p
                    pe.g = g
                    pe.w = wn
                    n = n + 1
                else
                    slots[key] = nil
                    del = del + 1
                end
            end
        end
    end
    -- lompatan yang terjadi SETELAH jam dunia save yang dimuat tidak pernah terjadi di dunia ini: buang
    local jl = WDC.djumps
    for i = #jl, 1, -1 do
        if jl[i][3] and jl[i][1] >= wn - 1 then
            table.remove(jl, i)
        end
    end
    local rl = WDC.drains
    for i = #rl, 1, -1 do
        local r = rl[i]
        if r.p then
            if r.s >= wn - 1 then
                table.remove(rl, i)
            elseif r.e ~= nil and r.e > wn then
                r.e = wn                    -- hujan yang berlangsung melewati save yang dimuat: potong di sini
            end
        end
    end
    if n > 0 or del > 0 then
        WDC.dlog("DRY-ULANG", string.format("dunia lebih lama dari catatan: dari %d catatan, %d dimundurkan, %d dibuang (wn=%.0f)",
            tot, n, del, wn))
    end
end

-- Inti penyimpanan: perbarui kemajuan semua rack yang dipantau lalu tulis ke file (hanya bila isinya berubah).
-- Dibungkus WDC.drysave supaya error tidak diam-diam.
WDC.drysave_raw = function()
    if not WDC.dloaded or WDC.dfile == nil then
        return
    end
    WDC.dtravel()
    if WDC.dtravelworld ~= TheWorld then
        return                              -- jam dunia belum siap: tunda simpan
    end
    local wn = WDC.dryworld()
    local da, dd, ab, db = WDC.dryclock()
    local bigflag = WDC.dc.big ~= false
    local ret = WDC.dryret
    local newp = {}
    local function put(rk, key, p, g, w)
        local t = newp[rk]
        if t == nil then
            t = {}
            newp[rk] = t
        end
        t[key] = { p = p, g = g, w = w }
    end
    -- rack biasa (di darat, di kapal, Hermit)
    for rack in pairs(WDC.dracks) do
        if rack:IsValid() and rack.prefab ~= "woby_rack_container" and rack.cp_drys ~= nil then
            local rk = WDC.drykey(rack)
            if rk ~= nil then
                local immune = rack:HasTag("rainimmunity")
                for key, st in pairs(rack.cp_drys) do
                    local total = WDC.drytotal({ prefab = st.prefab })
                    local dl = st.imm and (da - st.la) or (dd - st.ld)
                    if dl > 0 then
                        st.prog = st.prog + dl
                    end
                    st.la = da
                    st.ld = dd
                    st.imm = immune
                    if total == nil or st.prog >= total + ret then
                        rack.cp_drys[key] = nil
                    else
                        put(rk, key, st.prefab, st.prog, wn)
                    end
                end
            end
        end
    end
    -- rack Woby: tabel bersama, jam khusus Woby; w = -1 berarti waktu tidak bertambah (Woby sedang kecil)
    if WDC.wtabworld == TheWorld and WDC.wtab ~= nil then
        local wl = WDC.wlast
        local immune = nil
        if wl ~= nil and wl:IsValid() then
            immune = wl:HasTag("rainimmunity")
        end
        for key, st in pairs(WDC.wtab) do
            local total = WDC.drytotal({ prefab = st.prefab })
            local dl = st.imm and (ab - st.la) or (db - st.ld)
            if dl > 0 then
                st.prog = st.prog + dl
            end
            st.la = ab
            st.ld = db
            if immune ~= nil then
                st.imm = immune
            end
            if total == nil or st.prog >= total + ret then
                WDC.wtab[key] = nil
            else
                put("woby_rack_container:0:0", key, st.prefab, st.prog, bigflag and wn or -1)
            end
        end
    end
    -- catatan lama yang belum dipakai di sesi ini tetap disimpan selama belum kedaluwarsa
    for rk, slots in pairs(WDC.dpers) do
        for key, pe in pairs(slots) do
            if newp[rk] == nil or newp[rk][key] == nil then
                if pe.p:sub(1, 1) == "~" then
                    if pe.w >= wn - ret then
                        put(rk, key, pe.p, pe.g, pe.w)
                    end
                else
                    local total = WDC.drytotal({ prefab = pe.p })
                    local el = (pe.w >= 0) and WDC.dsimspan(pe.w, wn) or 0
                    if total ~= nil and pe.g + el < total + ret then
                        put(rk, key, pe.p, pe.g, pe.w)
                    end
                end
            end
        end
    end
    WDC.dpers = newp
    local lines = {}
    for rk, slots in pairs(newp) do
        for key, e in pairs(slots) do
            lines[#lines + 1] = string.format("%s|%s|%s|%.1f|%.1f", rk, tostring(key), e.p, e.g, e.w)
        end
    end
    for i = #WDC.djumps, 1, -1 do
        if WDC.djumps[i][2] < wn - 2 * ret then
            table.remove(WDC.djumps, i)
        end
    end
    for i = #WDC.drains, 1, -1 do
        local r = WDC.drains[i]
        if r.e ~= nil and r.e < wn - 2 * ret then
            table.remove(WDC.drains, i)
        end
    end
    for _, jm in ipairs(WDC.djumps) do
        lines[#lines + 1] = string.format("J|%.1f|%.1f", jm[1], jm[2])
    end
    for _, r in ipairs(WDC.drains) do
        lines[#lines + 1] = string.format("R|%.1f|%.1f", r.s, r.e or wn)
    end
    table.sort(lines)
    local str = table.concat(lines, "\n")
    if str ~= WDC.dlast then
        WDC.dlast = str
        SavePersistentString(WDC.dfile, str, false)
        WDC.dlog("DRY-SIMPAN", "n=" .. tostring(#lines) .. " wn=" .. tostring(wn))
    end
end

-- Pintu simpan: mencatat error penyimpanan (DRY-ERR-SIMPAN) yang kalau tidak akan diam-diam.
WDC.drysave = function()
    if not WDC.dloaded and not WDC.dwarnload then
        WDC.dwarnload = true
        WDC.dlog("DRY-SIMPAN", "ditunda: data lama belum selesai dimuat")
    end
    if WDC.dryworld() == nil and not WDC.dwarnwn then
        WDC.dwarnwn = true
        WDC.dlog("DRY-SIMPAN", "jam dunia tidak terbaca (wn=nil)")
    end
    local ok, err = pcall(WDC.drysave_raw)
    if not ok and WDC.dsaverr ~= tostring(err) then
        WDC.dsaverr = tostring(err)
        WDC.dlog("DRY-ERR-SIMPAN", tostring(err))
    end
end

-- ---------- Pemantau item yang membawa kemajuan ----------
-- Meniru aturan rack asli: item dijatuhkan ke tanah atau jumlah tumpukan berubah => kemajuan dilupakan.
-- Dijalankan selama item punya cp_dryref (di rack) atau cp_dryst (dibawa), lalu berhenti sendiri.
WDC.drywatch = function(item)
    if item.cp_drywt ~= nil then
        return
    end
    local function forget(inst, why)
        local ref = inst.cp_dryref
        WDC.dlog("DRY-JATUH", tostring(inst.prefab) .. " (" .. why .. ") kemajuan dilupakan")
        inst.cp_dryref = nil
        inst.cp_dryst = nil
        if ref ~= nil and ref.rack ~= nil then
            WDC.dryforget(ref.rack, ref.key)       -- catatan slot di rack ikut dibuang
        end
    end
    if not item.cp_drylisten then
        item.cp_drylisten = true
        item:ListenForEvent("stacksizechange", function(inst)
            if inst.cp_dryref ~= nil or inst.cp_dryst ~= nil then
                forget(inst, "tumpukan berubah")
            end
        end)
    end
    local miss = 0
    local task
    local function step(inst)
        if not inst:IsValid() or (inst.cp_dryref == nil and inst.cp_dryst == nil) then
            task:Cancel()
            inst.cp_drywt = nil
            return
        end
        if inst:HasTag("INLIMBO") then       -- INLIMBO = item sedang di dalam wadah/tas; hilang bila di tanah
            miss = 0
        else
            miss = miss + 1
            if miss >= 2 then
                forget(inst, "jatuh ke tanah")
                task:Cancel()
                inst.cp_drywt = nil
            end
        end
    end
    task = item:DoPeriodicTask(0.25, function(inst)
        local ok, err = pcall(step, inst)
        if not ok then
            task:Cancel()
            inst.cp_drywt = nil
            WDC.dlog("DRY-ERR-PANTAU", tostring(err))
        end
    end)
    item.cp_drywt = task
end

-- ---------- Perhitungan sisa waktu ----------
-- Inti: mengembalikan sisa (detik), status jeda (hujan tanpa kebal), dan overdue (perkiraan sudah lewat lama
-- tapi item belum jadi). nil = bukan item yang sedang dikeringkan (mis. rack Woby kecil, total tidak diketahui).
-- Dipanggil hanya dari WDC.dryget (yang sudah memastikan item dryable dan holder = rack).
WDC.drycalc = function(tile, item, holder, key, tab)
    local iswoby = holder.prefab == "woby_rack_container"
    if iswoby then
        -- Hanya Woby besar (wobybig) yang mengeringkan; Woby kecil cuma tempat simpan.
        local par = nil
        pcall(function()
            par = holder.entity:GetParent()
            if par ~= nil and par.prefab == nil and par.GetGUID ~= nil then
                par = Ents[par:GetGUID()]
            end
        end)
        if par == nil then
            return nil
        end
        WDC.wlast = holder
        local isbig = par.prefab == "wobybig"
        -- cadangan: samakan status ukuran dengan yang terlihat di wadah
        if isbig and WDC.dc.big == false then
            pcall(WDC.wobyset, "big")
        elseif par.prefab == "wobysmall" and WDC.dc.big ~= false then
            pcall(WDC.wobyset, "small")
        end
        if not isbig then
            return nil
        end
    end
    local total = WDC.drytotal(item)
    if total == nil then
        return nil
    end
    WDC.dracks[holder] = true
    local immune = holder:HasTag("rainimmunity")
    local da, dd, ab, db = WDC.dryclock()
    if iswoby then
        da, dd = ab, db                    -- jam Woby: hanya berjalan saat Woby besar
    end
    local st = tab[key]
    if st ~= nil and st.prefab ~= item.prefab then
        st = nil                           -- item lain di slot ini: mulai baru
    end
    local changed = false
    if st == nil then
        local seed = item.cp_dryst         -- kemajuan yang dibawa dari wadah lain (item yang sama)
        item.cp_dryst = nil
        if seed == nil then
            -- kemajuan dari sesi sebelumnya / rack yang sempat hilang dari layar
            local rk = WDC.drykey(holder)
            local pt = rk ~= nil and WDC.dpers[rk] or nil
            local pe = pt ~= nil and pt[key] or nil
            if pe == nil then
                local ks = {}
                for k2 in pairs(WDC.dpers) do
                    if #ks < 6 then
                        ks[#ks + 1] = tostring(k2)
                    end
                end
                WDC.dlog("DRY-CARI", string.format("%s slot=%s rk=%s tidak ada; tersimpan=[%s]",
                    tostring(item.prefab), tostring(key), tostring(rk), table.concat(ks, " ; ")))
            elseif pe.p ~= item.prefab then
                WDC.dlog("DRY-CARI", string.format("%s slot=%s rk=%s prefab tersimpan=%s",
                    tostring(item.prefab), tostring(key), tostring(rk), tostring(pe.p)))
            else
                local wn = WDC.dryworld()
                local el = (wn ~= nil and pe.w >= 0) and WDC.dsimdry(pe.w, wn, not immune, false) or 0
                WDC.dlog("DRY-SEED", string.format("%s slot=%s rk=%s tersimpan=%.0f selang=%.0f total=%.0f",
                    tostring(item.prefab), tostring(key), tostring(rk), pe.g, el, total))
                -- item masih ada (mentah) = belum selesai: kemajuan tidak boleh melewati total
                local g = math.min(pe.g + el, total - 10)
                if g < 0 then
                    g = 0
                end
                seed = { prog = g }
            end
        end
        st = { prefab = item.prefab, prog = (seed ~= nil and seed.prog) or 0, la = da, ld = dd,
            imm = immune, rn = WDC.dc.rain }
        tab[key] = st
        WDC.dryschedule()
    else
        -- selang waktu sejak pembacaan terakhir dihitung dengan status kebal di AWAL selang
        local d = st.imm and (da - st.la) or (dd - st.ld)
        if d > 0 then
            st.prog = st.prog + d
        end
        st.la = da
        st.ld = dd
        if st.imm ~= immune or st.rn ~= WDC.dc.rain then
            changed = true
            st.imm = immune
            st.rn = WDC.dc.rain
        end
    end
    local ref = item.cp_dryref
    if ref == nil or ref.rack ~= holder or ref.key ~= key then
        item.cp_dryref = { rack = holder, key = key }
    end
    local rem = total - st.prog
    if changed then
        WDC.dlog("DRY-STATE", string.format("%s slot=%s hujan=%s kebal=%s sisa=%.0f",
            tostring(item.prefab), tostring(key), tostring(WDC.dc.rain), tostring(immune), rem))
    end
    local overdue = false
    if rem < 1 then
        rem = 1
        overdue = st.prog >= total + 45    -- perkiraan sudah habis lama tapi item belum jadi
    end
    return rem, (WDC.dc.rain and not immune), overdue
end

-- Pintu pembacaan: penjaga + aturan pembersihan catatan, lalu WDC.drycalc.
-- Urutan aturan (jangan ditukar):
--   0. dtravel (pulihkan catatan bila dunia dimuat dari save lama) dan peringatan DRY-BALAP
--   1. item bertanda cp_dryout (pernah terlihat di luar rack) = item datang dari luar: catatan lama slot dibuang
--   2. catatan tersimpan yang sudah basi (lewat total + 600 detik) untuk slot ini dibuang
--   3. WDC.drycalc menghitung; lalu pantau item (WDC.drywatch) dan catat pemakaian kemajuan bawaan
WDC.dryget = function(tile, item)
    if item == nil or not item:HasTag("dryable") then
        return nil
    end
    WDC.dtravel()
    local holder = WDC.holder(tile, item)
    if holder == nil or not WDC.dryracks[holder.prefab] then
        return nil
    end
    if not WDC.dloaded and not WDC.dwarnrace then
        WDC.dwarnrace = true
        WDC.dlog("DRY-BALAP", "rack dibaca sebelum data lama selesai dimuat")
    end
    local slot = tile ~= nil and tile.parent or nil
    local num = slot ~= nil and slot.num or nil
    local key = num ~= nil and num or ("p_" .. tostring(item.prefab))
    local tab = WDC.drytab(holder)
    -- aturan 1
    if item.cp_dryout then
        item.cp_dryout = nil
        if tab[key] ~= nil then
            WDC.dlog("DRY-BARU", string.format("%s slot=%s catatan lama slot dibuang (item datang dari luar rack)",
                tostring(item.prefab), tostring(key)))
            tab[key] = nil
        end
        local rk0 = WDC.drykey(holder)
        local pt0 = rk0 ~= nil and WDC.dpers[rk0] or nil
        if pt0 ~= nil and pt0[key] ~= nil then
            pt0[key] = nil
        end
    end
    -- aturan 2
    if WDC.dtravelworld == TheWorld and tab[key] == nil then
        local rk1 = WDC.drykey(holder)
        local pt1 = rk1 ~= nil and WDC.dpers[rk1] or nil
        local pe1 = pt1 ~= nil and pt1[key] or nil
        local total1 = WDC.drytotal(item)
        local wn1 = WDC.dryworld()
        if pe1 ~= nil and pe1.p == item.prefab and total1 ~= nil and wn1 ~= nil then
            local el1 = (pe1.w >= 0) and WDC.dsimspan(pe1.w, wn1) or 0
            if pe1.g + el1 >= total1 + 600 then
                pt1[key] = nil             -- catatan basi (item lama sudah lama selesai): item ini mulai baru
            end
        end
    end
    -- aturan 3
    local had = item.cp_dryst ~= nil
    local rem, paused, overdue = WDC.drycalc(tile, item, holder, key, tab)
    if rem ~= nil then
        if had and item.cp_dryst == nil then
            WDC.dlog("DRY-PAKAI-BAWAAN", tostring(item.prefab) .. " sisa=" .. string.format("%.0f", rem))
        end
        WDC.drywatch(item)
    end
    return rem, paused, overdue
end

-- ---------- Tampilan ----------
WDC.dryfire = function(self, item)
    self.cp_sptask = nil
    if self.cp_txt == nil or not self.cp_dry or not self.cp_spoilshown
        or item == nil or not item:IsValid() then
        return
    end
    pcall(WDC.dryshow, self, item)
end

-- Menulis teks pengeringan di tile. true = tile ditangani (teks dan jadwal penyegaran sudah diatur).
WDC.dryshow = function(self, item)
    local rem, paused, overdue = WDC.dryget(self, item)
    if rem == nil then
        return false
    end
    self.cp_txtwant = true
    if not EnsureSpoilText(self) then
        return false
    end
    self.cp_dry = true
    SetSpoilTextString(self, overdue and "..." or SpoilFormatTime(rem, true))
    local ckey = paused and 2 or 1
    if self.cp_drycol ~= ckey then
        self.cp_drycol = ckey
        local c = paused and WDC.drycol.pause or WDC.drycol.run
        self.cp_txt:SetColour(c[1], c[2], c[3], 1)
    end
    StopSpoilTimer(self)
    local delay
    if paused or WDC.dc.rain then
        delay = 1                           -- saat hujan cek tiap 1 detik (status kebal bisa berubah)
    else
        delay = SpoilNextDelay(rem, true, 1) or (rem > 1 and 5 or 2)
        if delay > 5 then
            delay = 5
        end
    end
    local ok, task = pcall(function()
        return self.inst:DoTaskInTime(delay, function()
            WDC.dryfire(self, item)
        end)
    end)
    if ok then
        self.cp_sptask = task
    end
    return true
end

-- Dipanggil bila item BUKAN sedang ditangani sebagai item rack (tas, kursor, rack tapi bukan dryable).
--   * Di rack tapi bukan dryable (jerky / produk jadi): slot dibersihkan (tersimpan sebagai batu nisan).
--   * Di wadah lain: tandai item pernah di luar rack (cp_dryout) dan, bila item baru dari rack (cp_dryref),
--     bawa kemajuannya (cp_dryst) dengan aturan rack asli: lanjut minimal 10 detik.
WDC.drynote = function(tile, item)
    local holder = WDC.holder(tile, item)
    if holder == nil then
        return
    end
    if WDC.dryracks[holder.prefab] then
        local slot = tile.parent
        local num = slot ~= nil and slot.num or nil
        if num ~= nil and not item:HasTag("dryable") then
            WDC.dryforget(holder, num)     -- jerky / produk jadi: slot bersih
        end
        return
    end
    if item:HasTag("dryable") then
        item.cp_dryout = true              -- terlihat di luar rack
    end
    local ref = item.cp_dryref
    if ref ~= nil then
        item.cp_dryref = nil
        local r = ref.rack
        if r ~= nil then
            local tab = WDC.drytab(r)
            local st = tab[ref.key]
            if st ~= nil and st.prefab == item.prefab then
                local prog = st.prog
                local total = WDC.drytotal(item)
                if total ~= nil and total - prog < 10 then
                    prog = total - 10        -- aturan rack asli: waktu lanjut minimal 10 detik
                end
                if prog < 0 then
                    prog = 0
                end
                item.cp_dryst = { prog = prog }
                WDC.dlog("DRY-BAWA", string.format("%s kemajuan=%.0f", tostring(item.prefab), prog))
                WDC.dryforget(r, ref.key)
                WDC.drywatch(item)
            end
        end
    end
end

-- Titik masuk dari UpdateSpoilText. true = item sedang dikeringkan (teks dan ikon sudah diurus di sini).
WDC.DryApply = function(self, item)
    local ok, res = pcall(WDC.dryshow, self, item)
    if not ok and not WDC.dryerr then
        WDC.dryerr = true
        WDC.dlog("DRY-ERR", tostring(res))
    end
    if ok and res then
        self.cp_sp_on = false
        if WDC.ico_on then
            WDC.icon_set(self, nil)       -- tanpa ikon matahari / salju saat pengeringan
        end
        return true
    end
    if item ~= nil then
        pcall(WDC.drynote, self, item)
    end
    if self.cp_dry then
        self.cp_dry = nil
        self.cp_drycol = nil
        self.cp_txtkey = nil               -- paksa warna teks normal dipasang ulang
        if self.cp_txt ~= nil then
            self.cp_txt:SetColour(1, 1, 1, 1)
        end
    end
    return false
end
-- ===== Akhir modul pengeringan =====

-- Tampilan item yang busuknya berhenti: fulllighter di Mushlight/Glowcap = teal mint, barang beku = biru cold. Semua angka bisa disetel di sini.
WDC.glowbg = { 0.20, 0.62, 0.52 }             -- latar penuh teal mint (R, G, B), makin kecil makin gelap
WDC.glowtxt = { 0.82, 1.00, 0.93 }            -- teks dan coretan fulllighter: mint pucat supaya terbaca di atas latar teal
-- Tema warna Enlightened Shard yang sudah diisi spora (merah / hijau / biru), dibaca dari nama gambar inventory-nya.
-- Berlaku HANYA untuk item di Mushlight / Glowcap yang berisi shard berwarna. Shard polos, serta isi Shard / Crown, tetap teal di atas.
-- idx = penanda warna (supaya latar langsung dicat ulang saat tema berganti); bg = latar penuh; txt = teks dan coretan.
WDC.glowthemes = {
    red   = { idx = 101, bg = { 0.86, 0.27, 0.20 }, txt = { 1.00, 0.88, 0.84 } },   -- merah dengan sedikit jingga, seperti ikon shard merah
    green = { idx = 102, bg = { 0.42, 0.78, 0.26 }, txt = { 0.93, 1.00, 0.82 } },   -- hijau muda (lime) seperti ikon shard hijau
    blue  = { idx = 103, bg = { 0.28, 0.34, 0.82 }, txt = { 0.85, 0.88, 1.00 } },
}
WDC.coldbg = { 0.22, 0.58, 0.80 }             -- latar penuh barang beku: biru cold
WDC.coldtxt = { 120 / 255, 225 / 255, 1.0 }   -- teks dan coretan barang beku: sama dengan teks fase cold Thermal Stone
WDC.strikechar = 0.33                 -- cadangan bila pengukuran teks gagal: lebar tiap karakter = ukuran teks x angka ini
WDC.strikepad = 4                     -- coretan dilebihkan sekian satuan dari lebar teks (ke kiri); 0 = pas dengan teks
WDC.strikethick = 1.5                   -- tebal coretan fulllighter (1 = tipis dan paling konsisten; naikkan ke 2 bila terlalu tipis)
WDC.strikethickcold = 1               -- tebal coretan barang beku (tipis)
WDC.strikeoff = 0                     -- geser coretan ke atas (+) atau bawah (-)

-- Ukur lebar teks sungguhan dengan satu widget Text pengukur (dibuat sekali, tidak ditampilkan). nil bila gagal.
WDC.strikemeasure = function(str, size)
    local w = nil
    pcall(function()
        if WDC.strikemeas == nil and SpoilText ~= nil then
            WDC.strikemeas = SpoilText(NUMBERFONT, size)
        end
        local m = WDC.strikemeas
        if m ~= nil then
            m:SetSize(size)
            m:SetString(str)
            local rw = m:GetRegionSize()
            if type(rw) == "number" and rw > 0 then
                w = rw
            end
        end
    end)
    return w
end

-- Coretan di atas teks spoilage: satu gambar tipis per tile, dibuat sekali saat pertama dibutuhkan, tanpa proses per-frame.
-- on = "glow" (fulllighter) / "cold" (beku) = tampilkan dengan warna penyebabnya; false = sembunyikan.
WDC.strike_set = function(self, on)
    local s = self.cp_strike
    if not on then
        if s ~= nil then
            s:Hide()
        end
        return
    end
    if s == nil then
        s = MakeSpoilImage(self)
        if s == nil then
            return
        end
        s:MoveToFront()
        self.cp_strike = s
    end
    local str = self.cp_txtstr or ""
    local size = self.cp_txtsize or SPOIL_TXT_SIZE
    local measured = WDC.strikemeasure(str, size)
    local guess = #str * size * WDC.strikechar
    local len = (measured or guess) + WDC.strikepad
    if not WDC.strikelog then
        WDC.strikelog = true
        WDC.ilog("[Item Status Display] coretan: teks=" .. str .. " ukuran=" .. size .. " ukur=" .. tostring(measured) .. " perkiraan=" .. guess)
    end
    len = math.floor(math.min(self.cp_w - 2 * SPOIL_TXT_INSET_X, len) + 0.5)
    local rh = SPOIL_TXT_SIZE + 4
    local right = -SPOIL_TXT_INSET_X + self.cp_w / 2                 -- tepi kanan teks
    local cy = -self.cp_h / 2 + SPOIL_TXT_INSET_Y + rh / 2            -- tinggi tengah teks
    local th = (on == "cold") and WDC.strikethickcold or WDC.strikethick
    local sy = math.floor(cy + WDC.strikeoff + 0.5)
    if th % 2 == 1 then
        sy = sy + 0.5                               -- tebal ganjil: tengah di setengah satuan agar tepinya rapi
    end
    s:SetSize(len, th)
    s:SetPosition(right - len / 2, sy, 0)
    local gth = self.cp_gth                                        -- tema warna shard (nil = teal biasa), diatur di UpdateSpoilText
    local c = (on == "cold") and WDC.coldtxt or (gth ~= nil and gth.txt or WDC.glowtxt)
    s:SetTint(c[1], c[2], c[3], 1)
    s:Show()
end

-- ===== Jeda busuk: deteksi (pausekind), tahan angka (pausehold), lanjut hitung mundur (pauseresume) =====
-- Jenis jeda busuk: "glow" = fulllighter di Mushlight/Glowcap, "cold" = barang beku (Ice Box / suhu di bawah 0), nil = tidak dijeda.
-- Hanya item bertag "frozen" yang bisa "cold", jadi makanan biasa langsung lolos tanpa hitung apa pun.
WDC.pausekind = function(tile, item)
    if item == nil then
        return nil
    end
    local hd = WDC.holder(tile, item)
    if hd == nil then
        -- tile baru belum terpasang di slot (mis. item baru diseret): ikuti status jeda terakhir supaya warna tidak berkedip
        local hv = item.cp_hold
        return hv ~= nil and hv.kind or nil
    end
    if WDC.glowholder(hd) or WDC.alwayspause[hd.prefab] then
        return "glow"
    end
    if item:HasTag("frozen") and WDC.perishmult(tile, item) == 0 then
        return "cold"
    end
    return nil
end

-- Tahan angka waktu saat item mulai dijeda (fulllighter / beku): yang ditahan adalah angka yang BENAR-BENAR sedang tampil
-- di tile (self.cp_lastsec) bila berasal dari wadah yang sama; bila tidak (item baru masuk dari wadah lain, atau slot baru
-- terlihat sudah dalam keadaan jeda) dihitung dengan laju wadah ini. Selama wadah sama, angka ini dipakai terus (diam).
-- Disimpan juga laju (mult) dan batas bawah (floor) saat itu supaya WDC.pauseresume bisa melanjutkan persis dari angka ini.
-- nil = gagal: teks jatuh kembali ke persen.
WDC.pausehold = function(self, item, pe, kind)
    local hd = WDC.holder(self, item)
    local hv = item.cp_hold
    -- angka yang ditahan masih berlaku selama wadahnya sama (atau belum terbaca karena tile baru diseret)
    if hv ~= nil and (hd == nil or hv.holder == hd) then
        return hv.val
    end
    local per = item.components ~= nil and item.components.perishable or nil
    local raw = nil
    if per ~= nil and type(per.perishremainingtime) == "number" then
        raw = per.perishremainingtime
    end
    local val = self.cp_lastsec
    if val ~= nil and self.cp_lasth ~= (hd or false) then
        val = nil          -- angka yang tampil berasal dari wadah lain: jangan dipakai, hitung untuk wadah ini
    end
    if type(val) ~= "number" then
        -- hitung dengan alur normal, status jeda "dimatikan" sementara (WDC.unfreeze)
        WDC.unfreeze = true
        local ok, v = pcall(function()
            if SpoilSync(self, item, pe) then
                return SpoilNow(self, item)
            end
            return nil
        end)
        WDC.unfreeze = nil
        if ok and type(v) == "number" then
            val = v
        end
    end
    if type(val) == "number" then
        WDC.unfreeze = true
        local okm, mm = pcall(WDC.perishmult, self, item)
        WDC.unfreeze = nil
        local st = item.cp_sp
        item.cp_hold = {
            val = val, pe = pe, holder = hd, raw = raw, kind = kind,
            mult = (okm and type(mm) == "number") and mm or nil,
            floor = (st ~= nil and st.pe == pe) and st.floor or nil,
        }
        return val
    end
    return nil
end

-- Jeda berakhir. Host (angka asli ada): lanjut 1 detik per detik dari angka yang ditahan (item.cp_loc / item.cp_ex).
-- Client (hanya persen, seperti di sisi lo): bangun ulang state hitung mundur dari angka yang ditahan, dikonversi ke laju
-- wadah sekarang (hv.mult / laju baru), JANGAN hitung ulang dari persen karena itu selalu jatuh ke puncak rentang (angka loncat naik).
-- Persen berubah selama jeda, atau laju tidak terbaca: terpaksa hitung ulang dari persen.
WDC.pauseresume = function(self, item, hnow, pe)
    local hv = item.cp_hold
    item.cp_hold = nil
    item.cp_loc = nil
    if hv == nil then
        return
    end
    item.cp_ex = nil
    item.cp_sp = nil
    item.cp_sv = nil
    local per = item.components ~= nil and item.components.perishable or nil
    if per ~= nil and type(per.perishremainingtime) == "number" then
        local raw = per.perishremainingtime
        if hv.holder == hnow and hv.raw == raw then
            item.cp_loc = { val = hv.val, t0 = GetTime(), raw = raw }
        else
            item.cp_ex = { raw = raw, t = GetTime() - 12 }
        end
    elseif hv.mult ~= nil and hv.mult > 0 and pe ~= nil and hv.pe == pe then
        local ok, mnow = pcall(WDC.perishmult, self, item)
        if ok and type(mnow) == "number" and mnow > 0 then
            local f = hv.mult / mnow
            item.cp_sp = { pe = pe, base = hv.val * f, floor = (hv.floor or 0) * f, t0 = GetTime(), rate = 1, mult = mnow }
        end
    end
end

local function UpdateSpoilText(self, item, region, pe, p, r, g, b)
    if WDC.dryon and WDC.DryApply(self, item) then
        return
    end
    local want = spoil_text ~= 0
    -- Item dijeda (busuk berhenti): pk = "glow" (fulllighter di Mushlight/Glowcap) atau "cold" (barang beku).
    -- Teks tetap tampil (waktu atau persen sesuai pilihan), dicoret, dan berwarna sesuai penyebab (di bawah).
    local pk = want and WDC.pausekind(self, item) or nil
    -- Mode waktu: sembunyikan teks hanya bila pengali 0 tanpa penyebab yang dikenal (bukan fulllighter / beku),
    -- atau kesegarannya pulih dan sudah penuh (Fish Box).
    if want and WDC.tmode(self, item) == 2 then
        local m = WDC.perishmult(self, item)
        if (m == 0 and not pk) or (m < 0 and pe >= 0.999) then
            want = false
        end
    end
    -- Tile baru belum terpasang di slot, jadi wadahnya belum terbaca dan teks pertama bisa salah mode (persen / hitung mundur
    -- Fish Box). Jangan tampilkan dulu: InvSlot:SetTile menghitung ulang di frame yang sama (sebelum digambar).
    -- Cadangan: pengecekan frame berikutnya menandai cp_pdone, sehingga teks tidak pernah tertahan.
    if want and self.parent == nil and WDC.slotok and not self.cp_pdone then
        want = false
    end
    self.cp_txtwant = want
    -- Ikon status: panah naik = kesegaran pulih, salju / matahari = suhu.
    -- Item dijeda (pengali 0): tanpa ikon, ditandai latar penuh + teks dicoret.
    if WDC.ico_on then
        local kind = nil
        if spoil_text ~= 0 then
            local mi = WDC.perishmult(self, item)
            if mi == 0 then
                kind = nil
            elseif mi < 0 then
                if pe < 0.999 then
                    kind = "up"
                end
            elseif want then
                local tm = WDC.tempmult()
                if tm < 0.98 then
                    if not item:HasTag("frozen") then
                        kind = "snow"                   -- barang es tidak pernah mendapat ikon salju
                    end
                elseif tm > 1.02 then
                    kind = "sun"
                end
            end
        end
        WDC.icon_set(self, kind)
    end
    if not want or not EnsureSpoilText(self) then
        WDC.strike_set(self, false)
        StopSpoilTimer(self)
        return
    end

    -- Item dijeda + format Time: tampil angka yang ditahan (diam, tanpa hitung mundur).
    -- Jeda berakhir: hitung mundur lanjut dari angka itu.
    local pstr = nil
    if pk then
        if spoil_text == 2 then
            local hv = WDC.pausehold(self, item, pe, pk)
            if hv ~= nil then
                self.cp_sp_on = false        -- tidak ada hitung mundur selama dijeda
                pstr = SpoilFormatTime(hv, WDC.fullfmt(item, self))
            end
        end
    elseif item.cp_hold ~= nil then
        WDC.pauseresume(self, item, WDC.holder(self, item), pe)
    end
    SetSpoilTextString(self, pstr or SpoilTextString(self, item, region, pe, p))
    ScheduleSpoilTimer(self, item)

    -- warna teks: mint pucat (fulllighter, atau warna shard berwarna di Mushlight) / biru cold (beku), atau putih biasa,
    -- atau Match Fill = versi pucat warna isian
    local gth = (pk == "glow") and WDC.glowthemes[WDC.glowtheme(self, item) or ""] or nil
    self.cp_gth = gth                                             -- dipakai juga oleh WDC.strike_set (warna coretan)
    if pk then
        local pkey = gth ~= nil and (pk .. gth.idx) or pk         -- ganti tema memicu warna teks dipasang ulang
        if self.cp_txtglow ~= pkey then
            self.cp_txtglow = pkey
            local c = (pk == "cold") and WDC.coldtxt or (gth ~= nil and gth.txt or WDC.glowtxt)
            self.cp_txt:SetColour(c[1], c[2], c[3], 1)
        end
    else
        if self.cp_txtglow then
            self.cp_txtglow = nil
            self.cp_txtkey = nil                                  -- paksa warna normal dipasang ulang
            self.cp_txt:SetColour(1, 1, 1, 1)
        end
        if spoil_tcolour == 2 and self.cp_txtkey ~= self.cp_spoilkey then
            self.cp_txtkey = self.cp_spoilkey
            self.cp_txt:SetColour(SpoilMix(r, 1, 0.6), SpoilMix(g, 1, 0.6), SpoilMix(b, 1, 0.6), 1)
        end
    end
    WDC.strike_set(self, pk or false)                             -- coretan hanya saat dijeda
end

local function ApplySpoil(self, percent)
    if type(percent) ~= "number" then
        return
    end
    self.cp_apct = percent      -- dipakai untuk hitung ulang saat tile dipasang ke slot (lihat InvSlot:SetTile)
    WDC.tiles[self] = true

    -- bukan makanan (perkakas, senjata, dll), sedang di-drag, atau game menyembunyikan meter: sembunyikan
    local item = self.item
    if item == nil or self.cp_spoilhidden or self.dragging or self.cp_spoildrag
        or self.HasSpoilage == nil or not self:HasSpoilage() then
        SetSpoilShown(self, false)
        return
    end

    local p = percent
    if p < 0 then p = 0 elseif p > 1 then p = 1 end

    if not EnsureSpoilParts(self) then
        return
    end

    local region = SpoilRegion(item)
    local pe = SpoilEffective(region, p)
    local idx, r, g, b = SpoilColour(region, pe, spoil_style == 3)
    -- Item dijeda (busuk berhenti): latar penuh. fulllighter = teal mint (atau warna shard berwarna di Mushlight),
    -- beku = biru cold. idx 99 / 98 / 101-103 = penanda khusus supaya langsung dicat ulang saat status atau tema berubah.
    local pk = WDC.pausekind(self, item)
    local glow = pk ~= nil
    if pk == "glow" then
        local th = WDC.glowthemes[WDC.glowtheme(self, item) or ""]
        if th ~= nil then
            idx = th.idx
            r, g, b = th.bg[1], th.bg[2], th.bg[3]
        else
            idx = 99
            r, g, b = WDC.glowbg[1], WDC.glowbg[2], WDC.glowbg[3]
        end
    elseif pk == "cold" then
        idx = 98
        r, g, b = WDC.coldbg[1], WDC.coldbg[2], WDC.coldbg[3]
    end

    local key = idx * 1000 + math.floor(pe * 100 + 0.5)
    local changed = (key ~= self.cp_spoilkey)
    if changed then
        self.cp_spoilkey = key
        PaintSpoil(self, pe, r, g, b, glow)
    end
    UpdateSpoilText(self, item, region, pe, p, r, g, b)

    -- Tampilkan ulang widget hanya bila ada yang berubah (warna/segmen, teks mulai atau berhenti tampil,
    -- atau sebelumnya disembunyikan). Panggilan berulang dengan data yang sama tidak melakukan apa-apa.
    local want = self.cp_txtwant and true or false
    if changed or not self.cp_spoilshown or want ~= self.cp_lastwant then
        self.cp_lastwant = want
        SetSpoilShown(self, true)
    end
    HideVanillaMeter(self)
    -- log diagnostik: 3 sampel pertama, untuk dicek di client_log.txt
    if spoilsamples < 3 then
        spoilsamples = spoilsamples + 1
        WDC.ilog("[Item Status Display] spoilage " .. tostring(item.prefab) .. ": persen=" .. p
            .. " efektif=" .. pe .. " wilayah=" .. region .. " segmen=" .. idx
            .. " gaya=" .. spoil_style .. " tema=" .. spoil_theme .. " teks=" .. spoil_text .. " tampil=" .. spoil_when)
    end
end

local function SafeApplySpoil(self, percent)
    local ok, err = pcall(ApplySpoil, self, percent)
    if not ok and not spoilerrlogged then
        spoilerrlogged = true
        print("[Item Status Display] warna kebusukan error: " .. tostring(err))
    end
end

if spoil_on then
    if ItemTile.SetPerishPercent ~= nil then
        local _SetPerishPercent = ItemTile.SetPerishPercent
        function ItemTile:SetPerishPercent(percent, ...)
            _SetPerishPercent(self, percent, ...)
            -- Tile yang baru dibuat belum terpasang di slot, jadi wadahnya belum terbaca. Teks waktu disembunyikan
            -- sementara (lihat UpdateSpoilText), lalu dihitung ulang di frame berikutnya saat slot sudah terpasang.
            if self.parent == nil and not self.cp_recheck and self.inst ~= nil then
                local okt = pcall(function()
                    self.inst:DoTaskInTime(0, function()
                        self.cp_recheck = nil
                        self.cp_pdone = true
                        SafeApplySpoil(self, percent)
                    end)
                end)
                if okt then
                    self.cp_recheck = true
                end
            end
            SafeApplySpoil(self, percent)
        end
        -- Saat tile dipasang ke slot (item dipindah / wadah dibuka), wadahnya baru bisa dibaca. Hitung ulang teks saat itu
        -- juga, di frame yang sama sebelum digambar, supaya angka waktu langsung benar tanpa kedip.
        WDC.slotok = (spoil_text == 2 or (spoil_text ~= 0 and WDC.fishmode == 2) or WDC.dryon) and true or false
        if WDC.slotok then
            local okslot, InvSlotCls = pcall(require, "widgets/invslot")
            if okslot and type(InvSlotCls) == "table" and InvSlotCls.SetTile ~= nil then
                local _SetTile = InvSlotCls.SetTile
                function InvSlotCls:SetTile(tile, ...)
                    local r1, r2 = _SetTile(self, tile, ...)
                    if tile ~= nil and tile.cp_apct ~= nil and tile.parent ~= nil then
                        SafeApplySpoil(tile, tile.cp_apct)
                    end
                    return r1, r2
                end
            end
        end
        -- Pengecek berkala (1.5 detik): hitung ulang tile hanya bila statusnya berubah (barang beku saat suhu turun,
        -- ikon suhu, dsb.), karena item yang berhenti membusuk tidak mengirim perubahan persen.
        WDC.tilesig = function(tile, item)
            local m = WDC.perishmult(tile, item)
            local z = (m == 0) and "z" or ((m < 0) and "r" or "n")
            local tm = WDC.tempmult()
            local k = (tm < 0.98 and "s") or (tm > 1.02 and "u") or ""
            local pk = WDC.pausekind(tile, item)                  -- fulllighter (g) / beku (c)
            local gl = (pk == "glow" and ("g" .. (WDC.glowtheme(tile, item) or ""))) or (pk == "cold" and "c") or ""
            return z .. k .. gl
        end
        WDC.recheck = function()
            for tile in pairs(WDC.tiles) do
                local item = tile.item
                if item ~= nil and tile.cp_apct ~= nil and tile.inst ~= nil and tile.inst:IsValid() then
                    local sig = WDC.tilesig(tile, item)
                    if tile.cp_sig == nil then
                        tile.cp_sig = sig
                    elseif tile.cp_sig ~= sig then
                        tile.cp_sig = sig
                        SafeApplySpoil(tile, tile.cp_apct)
                    end
                end
            end
        end
        if WDC.playerpostinit ~= nil then
            WDC.playerpostinit(function(inst)
                inst:DoTaskInTime(0, function()
                    if inst == ThePlayer then
                        if WDC.hb ~= nil then
                            WDC.hb:Cancel()
                        end
                        WDC.hb = inst:DoPeriodicTask(1.5, function() pcall(WDC.recheck) end)
                    end
                end)
            end)
        end
        -- Saat item di-drag, bingkai + teks spoilage TETAP tampil dan hitung mundur tetap jalan (tidak disembunyikan).
        if ItemTile.StartDrag ~= nil then
            local _StartDrag = ItemTile.StartDrag
            function ItemTile:StartDrag(...)
                _StartDrag(self, ...)
                self.cp_spoildrag = true
                SetSpoilShown(self, false)
            end
        end
        if ItemTile.HideSpoilage ~= nil and ItemTile.ShowSpoilage ~= nil then
            local _HideSpoilage = ItemTile.HideSpoilage
            function ItemTile:HideSpoilage(...)
                _HideSpoilage(self, ...)
                self.cp_spoilhidden = true
                SetSpoilShown(self, false)
            end

            local _ShowSpoilage = ItemTile.ShowSpoilage
            function ItemTile:ShowSpoilage(...)
                _ShowSpoilage(self, ...)
                self.cp_spoilhidden = false
                if self.cp_parts ~= nil then
                    SetSpoilShown(self, true)
                    HideVanillaMeter(self)   -- ShowSpoilage bawaan menyalakan meter hijau lagi
                end
            end
        end
    else
        print("[Item Status Display] ItemTile:SetPerishPercent tidak ditemukan, warna kebusukan dimatikan.")
    end
end
------------------------------------------------------------------
-- Widget equip: jalur kebusukan (hambat, icehat, floral shirt, dll) + percobaan ulang gambar
--
-- Item pakai yang punya waktu busuk memakai jalur SetPerishPercent. Widget menampilkan kebalikan dari
-- opsi Spoilage Text: Percent -> sisa waktu, Time -> persen.
------------------------------------------------------------------
function WD.UpdateSpoil(self, percent)
    local item = self.item
    local slot = nil
    if item ~= nil and type(percent) == "number" and self.HasSpoilage ~= nil and self:HasSpoilage() then
        slot = WD.EquipSlot(item)
    end
    if slot == nil or not WD.Allowed(slot) then
        WD.Hide(self)
        return
    end

    local p = percent
    if p < 0 then p = 0 elseif p > 1 then p = 1 end
    local region = SpoilRegion(item)
    local pe = SpoilEffective(region, p)

    local text = nil
    if spoil_text == 1 then
        local rem = SpoilRemaining(item, pe, self)
        if rem ~= nil then
            text = SpoilFormatTime(rem, true)
        end
    end
    if text == nil then
        text = SpoilPercentInt(region, p) .. "%"
    end

    local wd = WD.Ensure(self)
    if wd == nil then
        return
    end
    WD.StopTick(wd)
    WD.Present(self, wd, text, pe)
end

function WD.SafeUpdateSpoil(self, percent)
    local ok, err = pcall(WD.UpdateSpoil, self, percent)
    if not ok and not WD.errlogged then
        WD.errlogged = true
        print("[Item Status Display] widget equip (kebusukan) error: " .. tostring(err))
    end
end

-- Gambar cp_bar (bar durability, warna kebusukan, latar widget) kadang belum bisa dimuat saat pertama kali
-- masuk dunia. Game lama mematikan fiturnya sampai sesi berikutnya; sekarang tiap tile mencoba ulang
-- otomatis (maksimal 6 kali, jeda 2, 4, 6, ... detik) dan membangun ulang tampilannya begitu gambar siap.
function WD.Retry(self)
    if self == nil or self.inst == nil or self.cp_retrypending then
        return
    end
    local n = (self.cp_retry or 0) + 1
    if n > 6 then
        return
    end
    self.cp_retry = n
    self.cp_retrypending = true

    if not WD.probelogged then
        WD.probelogged = true
        local ok, img = pcall(Image, "images/cp_bar.xml", "white.tex")
        if ok and img ~= nil and img.Kill ~= nil then
            img:Kill()
            print("[Item Status Display] gambar cp_bar gagal dimuat tadi, tes ulang berhasil. Mencoba lagi otomatis.")
        else
            print("[Item Status Display] gambar cp_bar belum bisa dimuat, mencoba lagi otomatis. Error: " .. tostring(img))
        end
    end

    pcall(function()
        self.inst:DoTaskInTime(2 * n, function()
            self.cp_retrypending = false
            barfailed = false
            spoilfailed = false
            if self.cp_lastpct ~= nil then
                pcall(self.SetPercent, self, self.cp_lastpct)
            end
            if self.cp_lastperish ~= nil and self.SetPerishPercent ~= nil then
                pcall(self.SetPerishPercent, self, self.cp_lastperish)
            end
        end)
    end)
end

if (WDC.show ~= 0 or spoil_on) and ItemTile.SetPerishPercent ~= nil then
    local _WdPerish = ItemTile.SetPerishPercent
    function ItemTile:SetPerishPercent(percent, ...)
        _WdPerish(self, percent, ...)
        self.cp_lastperish = percent
        if spoilfailed then
            WD.Retry(self)
        end
        if WDC.show ~= 0 then
            WD.SafeUpdateSpoil(self, percent)
            WD.Recheck(self)
        end
    end
end

------------------------------------------------------------------
-- Thermic tools (Ardent Axe, Pyretic Pickaxe, Heated Garden Hoe, Searing Shovel, Hotheaded Hammer)  [v17 final]
--
-- Tampilan di slot (sama di semua mode durability, tanpa persen / bar / widget equip):
--   * angka durability (Points) putih-hijau mengikuti Colour Settings, pojok kanan bawah; pindah ke kanan atas bila
--     teks suhu dipilih "bawah"
--   * Mode Suhu  : "60°"    hanya angka suhu asli (0 - 90)
--   * Mode Waktu : "3:15"   sisa waktu fase sekarang ("59s" di bawah 1 menit); fase cold berakhir di suhu 0 = patah
--   * Patah      : slot bersih; teks hanya tampil selama ada kenaikan suhu (<= BROKEN_SHOW detik), di mode waktu berupa
--                  sisa detik sampai pulih (suhu 60)
-- Fase mengikuti NAMA GAMBAR ikon yang diatur server (fumaroleaxe, _2, _3, _4), jadi warna / bingkai / latar selalu
-- sinkron dengan ikon: 1 cold (0-20), 2 mild (20-40), 3 warm (40-60), 4 hot (60-90). Patah di suhu 0, pulih di 60.
-- Gaya (opsi ThermoDisplayStyle): 1 teks berwarna, 2 bingkai tipis berdenyut saat dipanaskan, 3 latar berwarna.
--
-- Cara kerja suhu (semua murni sisi klien):
--   * Server hanya mengirim angka replica yang dibulatkan: angka = suhu asli + 156 di suhu >= 6.2; di bawahnya angka
--     "diregangkan" (dasar suhu 0 tampil -18). RealFromAngka() memetakannya kembali ke suhu asli lewat tabel MAP.
--   * Antara dua pergantian angka suhu asli diperkirakan kontinu dengan laju pendinginan SEG_TIME/(SEG_TIME+insulasi)
--     = 1 derajat per 7 detik (laju terukur dipakai bila wajar). Ikon yang berganti jadi patokan fase.
--
-- Titik gabung untuk fitur lain (mis. thermal stone): blok ini berdiri sendiri; Kind() hanya mengenali tools panas
-- (tag show_broken_ui / inventoryitemtemperature). Hook: ItemTile.UpdateTemperaturePercent, Refresh, SetPercent,
-- ShowSpoilage, StartDrag (masing-masing membungkus fungsi sebelumnya).
------------------------------------------------------------------
local okth, errth = pcall(function()
    local show = GMCD("ThermoShow")                 -- 0 mati, 1 teks berwarna (awal), 2 bingkai, 3 latar
    local slotstyle = show
    if slotstyle ~= 2 and slotstyle ~= 3 then slotstyle = 1 end
    if show ~= 0 then show = 1 end
    local toolfmt = GMCD("ThermoToolFormat")        -- 1 = waktu, 2 = suhu
    if toolfmt ~= 2 then toolfmt = 1 end
    local textsize = GMCD("ThermoTextSize")         -- 1 kecil, 2 sedang, 3 besar
    if textsize ~= 1 and textsize ~= 3 then textsize = 2 end
    local textpos = GMCD("ThermoTextPosition")      -- 1 bawah (awal), 2 atas
    if textpos ~= 2 then textpos = 1 end
    local items = GMCD("ThermoItems")               -- 1 = stone + tools (bawaan), 2 = stone saja, 3 = tools saja, 0 = mati
    if items ~= 0 and items ~= 2 and items ~= 3 then
        items = 1
    end
    local use_stone = (items == 1 or items == 2)
    local use_tool = (items == 1 or items == 3)
    if items == 0 then
        return
    end
    if show == 0 then
        return
    end
    if ItemTile.UpdateTemperaturePercent == nil or ItemTile.Refresh == nil then
        print("[Item Status Display] suhu: ItemTile:UpdateTemperaturePercent / Refresh tidak ditemukan, modul suhu dimatikan.")
        return
    end

    local okt, Text = pcall(require, "widgets/text")
    if not okt then
        Text = nil
    end
    local okw, Widget = pcall(require, "widgets/widget")
    if not okw then
        Widget = nil
    end

    -- Pengaturan manual -------------------------------------------------
    local DEBUG = WDC.logmode >= 1   -- aktif lewat pengaturan modinfo "Debug Log" (General ke atas): log diagnostik suhu tools ke client_log.txt

    -- Skala suhu
    local RAW_OFFSET = 156     -- replica = suhu asli + RAW_OFFSET (di suhu >= 6.2)
    -- Peta angka replica (replica - RAW_OFFSET) -> suhu asli: dua garis lurus. Angka 6.2 ke atas 1:1; di bawahnya angka
    -- "diregangkan" (dasar suhu 0 tampil -18). Dari log: ikon cold berganti di angka 20, patah di angka -18 = suhu 0.
    local MAP = { { -18, 0 }, { 6, 6 } }   -- persis dari inventoryitem_classified.lua: di bawah 6 derajat angka = 4 x suhu - 18, di atasnya 1:1
    local RQ = 0.5             -- angka replica = floor(suhu asli + RQ): 0.5 = dibulatkan (terbukti dari selisih ikon vs angka)
    local INSULATION = 180     -- insulasi thermic tools (INSULATION_MED_LARGE). Laju turun = SEG_TIME / (SEG_TIME + INSULATION)
    local WINDOW = 45          -- detik: jendela pengukuran laju (paling banyak 5 selang terakhir dipakai)
    local MINSPAN = 3          -- detik minimum antar titik sebelum laju dipercaya
    local RESET_GAP = 120      -- detik tanpa pengamatan: ukur ulang
    local JUMP = 1.5           -- selisih suhu sekaligus lebih besar dari ini: ukur ulang
    local PARK_MARGIN = 1.5    -- detik di atas waktu antar-angka normal tanpa pergantian = suhu "parkir" (hitungan diredupkan)

    -- Perilaku
    local HEAT_RECENT = 15     -- detik: suhu naik dalam rentang ini dianggap "sedang dipanaskan"
    local BROKEN_SHOW = 3      -- detik: saat patah, teks hanya tampil bila suhu naik dalam rentang ini (ada sumber panas)
    local HEAT_RATE_GUESS = 1.0   -- derajat/detik: perkiraan laju pemanasan sampai laju sebenarnya terukur
    local TICK = 0.5           -- detik: pembacaan ulang berkala (warna / waktu mengikuti ikon dengan jeda maksimal segini)

    -- Teks
    local DEG = "\194\176"     -- simbol derajat (UTF-8). Ganti "" kalau di font game tampil kotak
    local SIZE_FACTOR = ({ 0.85, 1.0, 1.2 })[textsize]   -- opsi Text Size: dikali ke teks suhu / waktu
    local TXT_BASE = 0.85      -- skala teks maksimum (teks panjang otomatis dikecilkan)
    local TXT_MAXW = 62        -- lebar maksimum teks (satuan layar); slot = sekitar 64
    local TXT_Y_TOP = 19       -- tinggi teks bila di atas ikon (angka durability di pojok kanan bawah)
    local TXT_Y_BOTTOM = -19   -- tinggi teks bila di bawah ikon (angka durability pindah ke pojok kanan atas)
    local TXT_XRATIO = 0.09    -- koreksi tengah: font angka menggambar glyph agak ke kiri. Masih kiri: naikkan (0.12). Jadi kekanan: turunkan (0.06)
    local DIG_SCALE = { 0.60, 0.67, 0.75 }   -- skala angka durability untuk Text Size kecil / sedang / besar
    local DIG_PAD = 2          -- jarak angka durability dari pojok slot
    local DIM_ALPHA = 0.55     -- kepekatan teks waktu saat suhu "parkir"

    -- Animasi bingkai (gaya 2), hanya berjalan saat dipanaskan
    local PULSE_PERIOD = 1.0   -- detik per satu denyut (masuk-keluar), tanpa jeda di tepi slot
    local PULSE_AMP = 0.11     -- seberapa jauh bingkai keluar dari slot (0.11 = sekitar 3.5 piksel per sisi)
    local PULSE_DT = 0.04      -- detik antar langkah animasi (25 kali per detik)

    -- Warna (0-255). Urutan fase: 1 cold, 2 mild, 3 warm, 4 hot.
    local WHITE = { 245, 240, 227 }                   -- gaya bingkai / latar dan teks patah: putih susu
    local NEON = {                                    -- gaya "teks berwarna"
        { 120, 225, 255 },         -- 1 cold: cyan (tetap)
        { 244, 214, 84 },          -- 2 mild: kuning emas lembut (tidak neon)
        { 242, 148, 58 },          -- 3 warm: oranye hangat
        { 240, 100, 88 },          -- 4 hot: merah salmon
        { 255, 120, 105 },         -- 5 patah
        { 226, 248, 255 },         -- 6 beku (angka <= freeze): putih es
        freeze = 5,                -- batas angka suhu untuk warna beku
    }
    local FILL = {                                    -- gaya "latar": { r, g, b, alpha }
        { 52, 110, 165, 0.88 },    -- cold   biru es
        { 215, 190, 45, 0.62 },    -- mild   kuning
        { 238, 112, 28, 0.70 },    -- warm   oranye (selaras oranye thermal stone, sedikit condong ke merah)
        { 200, 45, 35, 0.62 },     -- hot    merah
    }
    local EDGE_SHADE = { { 5, 0.24 }, { 5, 0.11 } }   -- bayangan tepi gaya latar: { tebal, alpha } dari tepi ke dalam
    local SHADE_COL = { 38, 28, 22 }                  -- warna garis bayangan (cokelat sangat gelap)
    local EQUIP_BASE = { 235, 205, 160 }              -- alas krem di bawah latar saat item dipakai (slot equip berwarna biru)
    local ACCENT = {                                  -- gaya "bingkai": warna garis
        { 72, 140, 205 },
        { 192, 166, 44 },
        { 210, 92, 30 },
        { 186, 50, 40 },
    }
    -- Palet khusus thermal stone (terpisah dari tools). Indeks = fase stone: 1 freeze, 2 cold, 3 netral, 4 warm, 5 hot.
    -- Fase netral (3) sengaja tanpa latar dan tanpa bingkai, jadi isinya false.
    local SP = {
        fill = {                                      -- gaya latar: { r, g, b, alpha }
            { 96, 168, 200, 0.86 },    -- freeze biru es bercampur putih, sedikit lebih gelap
            { 62, 128, 190, 0.88 },    -- cold   biru (selaras cold tools, sedikit lebih cerah)
            false,                     -- netral tanpa latar
            { 232, 205, 60, 0.66 },    -- warm   kuning
            { 240, 135, 35, 0.72 },    -- hot    oranye api
        },
        accent = {                                    -- gaya bingkai: garis luar (2 piksel)
            { 170, 220, 240 },         -- freeze putih es kebiruan
            { 90, 155, 225 },          -- cold   biru cerah
            false,
            { 240, 210, 70 },          -- warm   kuning cerah
            { 255, 135, 30 },          -- hot    oranye api
        },
        edge = {                                      -- gaya bingkai: garis dalam (1 piksel) = warna gelap senada
            { 55, 110, 150, 0.90 },
            { 30, 70, 130, 0.90 },
            false,
            { 150, 110, 10, 0.90 },
            { 165, 55, 10, 0.90 },
        },
    }
    local FRAME_THICK = 2      -- tebal garis bingkai; saat diam tepat di tepi slot, saat berdenyut keluar dari slot
    local FRAME_OUT = 1        -- bingkai diam digeser 1 unit ke luar, sejajar tepi luar bingkai basah bawaan (0 = tepat di tepi slot)
    ----------------------------------------------------------------------

    -- Batas fase dari TUNING game: B[1..4] = ambang (patah / cold / mild / warm), B[5] = maksimum.
    local tt = TUNING.FUMAROLETOOL_TEMPS
    local B = { 0, 20, 40, 60, 90 }
    if type(tt) == "table" and type(tt[1]) == "number" and type(tt[2]) == "number"
        and type(tt[3]) == "number" and type(tt[4]) == "number" then
        B = { tt[1], tt[2], tt[3], tt[4], B[5] }
    end
    if type(TUNING.FUMAROLETOOL_MAXTEMP) == "number" and TUNING.FUMAROLETOOL_MAXTEMP > B[4] then
        B[5] = TUNING.FUMAROLETOOL_MAXTEMP
    elseif type(TUNING.MAX_ENTITY_TEMP) == "number" and TUNING.MAX_ENTITY_TEMP > B[4] then
        B[5] = TUNING.MAX_ENTITY_TEMP
    end
    local SEG = type(TUNING.SEG_TIME) == "number" and TUNING.SEG_TIME or 30
    local RATE = SEG / (SEG + INSULATION)   -- derajat per detik (pendinginan pasif, nominal)

    local errlogged = false
    local thfail = false
    local dbgcount = {}
    local Safe

    -- Log diagnostik: hanya bila DEBUG, dan paling banyak `max` baris per jenis (kunci) agar log tidak penuh.
    local function Dbg(key, max, msg)
        if not DEBUG then
            return
        end
        local n = (dbgcount[key] or 0) + 1
        dbgcount[key] = n
        if n <= max then
            print("[Item Status Display] suhu " .. key .. ": " .. msg)
        end
    end

    if DEBUG then
        Dbg("mulai", 1, "batas fase=" .. B[1] .. "," .. B[2] .. "," .. B[3] .. "," .. B[4] .. "," .. B[5]
            .. " laju=" .. string.format("%.4f", RATE) .. " gaya=" .. slotstyle .. " posisi=" .. textpos .. " ukuran=" .. textsize)
    end

    -- Thermal stone dicek lewat prefab dulu, lalu tools (tools panas juga bertag "heatrock", tapi tag tools dicek sebelum tag heatrock).
    local function KindRaw(item)
        if item == nil then
            return nil
        end
        if item.prefab == "heatrock" or item.prefab == "dumbbell_heat" then
            return "stone"
        end
        -- Hanya tools fumarole yang masuk jalur thermic tools. Tag inventoryitemtemperature dan show_broken_ui juga
        -- dimiliki item lain (desiccant, desiccantboosted, trap_fumarole/Coals, lunarplant, voidcloth, dst.) yang bukan thermic tools.
        if type(item.prefab) == "string" and string.find(item.prefab, "^fumarole") ~= nil
            and (item:HasTag("show_broken_ui") or item:HasTag("inventoryitemtemperature")) then
            return "tool"
        end
        if item:HasTag("heatrock") then
            return "stone"
        end
        return nil
    end

    -- Jenis item yang dimatikan lewat opsi ThermoItems dianggap item biasa (tidak dikenali modul thermal).
    local function Kind(item)
        local k = KindRaw(item)
        if (k == "stone" and not use_stone) or (k == "tool" and not use_tool) then
            return nil
        end
        return k
    end
    -- Angka replica (replica - RAW_OFFSET) -> suhu asli lewat MAP (garis patah-patah; di atas titik terakhir 1:1).
    local function RealFromAngka(a)
        local n = #MAP
        if a >= MAP[n][1] then
            return a - MAP[n][1] + MAP[n][2]
        end
        if a <= MAP[1][1] then
            return MAP[1][2]
        end
        for i = 2, n do
            if a <= MAP[i][1] then
                local x0, y0, x1, y1 = MAP[i - 1][1], MAP[i - 1][2], MAP[i][1], MAP[i][2]
                return y0 + (a - x0) * (y1 - y0) / (x1 - x0)
            end
        end
        return a
    end

    -- Berapa derajat suhu asli untuk satu hitungan angka di suhu real tertentu (1 di atas 6.2, kecil di dekat dasar).
    local function Quantum(real)
        for i = 2, #MAP do
            if real < MAP[i][2] then
                return (MAP[i][2] - MAP[i - 1][2]) / (MAP[i][1] - MAP[i - 1][1])
            end
        end
        return 1
    end

    -- Suhu asli: komponen (host satu proses) atau replica lewat RealFromAngka.
    local function ToolTemp(item)
        local c = item.components
        local it = c ~= nil and c.inventoryitemtemperature or nil
        if it ~= nil and type(it.temperature) == "number" then
            return math.floor(it.temperature + RQ)
        end
        local rep = item.replica ~= nil and item.replica.inventoryitem or nil
        if rep ~= nil and rep.GetTemperature ~= nil then
            local ok, v = pcall(rep.GetTemperature, rep)
            if ok and type(v) == "number" then
                local a = v - RAW_OFFSET
                if a > -60 then   -- di bawah ini = belum tersinkron
                    return RealFromAngka(a)
                end
            end
        end
        return nil
    end

    local function IsEquipped(item)
        local ok, slot = pcall(WD.EquipSlot, item)
        return ok and slot ~= nil
    end

    -- Fase (1 cold, 2 mild, 3 warm, 4 hot) dari NAMA GAMBAR inventory. Server mengganti gambar tiap suhu melewati ambang
    -- (axe.lua: ChangeImageName "fumaroleaxe", "_2", "_3", "_4"), jadi ini sinyal fase yang pasti dan secepat ikon berganti.
    local function RangeFromImage(item)
        local rep = item.replica ~= nil and item.replica.inventoryitem or nil
        if rep == nil or rep.GetImage == nil then
            return nil
        end
        local ok, img = pcall(rep.GetImage, rep)
        if not ok or type(img) ~= "string" or img == "" then
            return nil
        end
        local d = string.match(img, "_(%d)%.tex$")
        if d == nil then
            return 1
        end
        local n = tonumber(d)
        if n ~= nil and n >= 2 and n <= 4 then
            return n
        end
        return nil
    end

    -- Sampel disimpan di ITEM (item.cp_th). Titik { waktu, suhu, sejajar }: "sejajar" = diambil tepat saat angka berganti.
    -- st.dir = arah terakhir (-1 mendingin, +1 memanas), st.rate = laju terukur (derajat/detik, bertanda),
    -- st.lastup = waktu terakhir suhu naik.
    local function Sample(st, v)
        local now = GetTime()
        local pts = st.pts
        if pts == nil or now - st.lastt > RESET_GAP then
            st.pts = { { now, v, false } }
            st.lastv, st.lastt, st.aligned, st.rate = v, now, false, nil
            if st.dir == nil then
                st.dir = -1
            end
            return
        end
        local last = pts[#pts]
        local dv = v - last[2]
        if math.abs(dv) < 0.0001 then
            return
        end
        if dv > 0 then
            st.lastup = now
        end
        st.dir = dv > 0 and 1 or -1
        if math.abs(dv) > JUMP then
            st.pts = { { now, v, false } }
            st.lastv, st.lastt, st.aligned, st.rate = v, now, false, nil
            return
        end
        if #pts >= 2 then
            local d1 = last[2] - pts[1][2]
            if d1 * dv < 0 then
                -- arah berbalik: ukur ulang dari titik terakhir
                pts = { last }
                st.pts = pts
                st.rate = nil
            end
        end
        if #pts == 1 and not pts[1][3] then
            pts = {}
            st.pts = pts
        end
        pts[#pts + 1] = { now, v, true }
        while #pts > 2 and now - pts[1][1] > WINDOW do
            table.remove(pts, 1)
        end
        while #pts > 6 do
            table.remove(pts, 1)   -- laju dari paling banyak 5 selang terakhir supaya cepat menyesuaikan saat lajunya berubah
        end
        st.lastv, st.lastt, st.aligned = v, now, true
        if #pts >= 2 then
            local first = pts[1]
            local span = now - first[1]
            if span >= MINSPAN then
                st.rate = (v - first[2]) / span
            end
        end
    end

    -- Laju pendinginan: pakai yang terukur bila cukup data dan wajar (0.3x sampai 10x nominal), kalau tidak nominal.
    local function CoolRate(st)
        local r = st.rate
        if r ~= nil and r < 0 and st.pts ~= nil and #st.pts >= 4 then
            r = -r
            if r > RATE * 0.3 and r < RATE * 10 then
                return r
            end
        end
        return RATE
    end

    -- Suhu asli perkiraan (kontinu). Satu hitungan angka = q derajat (Quantum). Suhu asli ada di [v - q*RQ, v + q*(1 - RQ)):
    -- saat angka baru berganti suhu ada di ujung rentang itu (atas bila mendingin, bawah bila memanas) lalu bergerak ke ujung
    -- lainnya. Mengembalikan perkiraan dan penanda "parkir" (mendingin tetapi angka tidak berganti lebih lama dari yang mungkin).
    local function Estimate(st, v, rc)
        local q = Quantum(v)
        local center = v + q * (0.5 - RQ)
        if st.aligned and st.lastt ~= nil then
            local el = GetTime() - st.lastt
            if (st.dir or -1) < 0 then
                if el > q / rc + PARK_MARGIN then
                    return center, true
                end
                local est = v + q * (1 - RQ) - rc * el
                if est < v - q * RQ then est = v - q * RQ end
                return est, false
            end
            local r = st.rate
            if r ~= nil and r > 0 then
                return v - q * RQ + math.min(q, r * el), false
            end
        end
        return center, false
    end

    -- Fase dari suhu (cadangan bila nama gambar tidak terbaca): fase i bila suhu > ambang i.
    local function PhaseOf(x)
        for i = 4, 2, -1 do
            if x > B[i] then
                return i
            end
        end
        return 1
    end

    -- Di bawah 1 menit: "59s". Mulai 1 menit: "1:05".
    local function Clock(secs)
        secs = math.floor(secs + 0.5)
        if secs < 0 then secs = 0 end
        if secs < 60 then
            return secs .. "s"
        end
        return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
    end

    -- Latar dan bingkai slot ---------------------------------------------------
    local function SlotSize(self)
        if self.cp_thw ~= nil then
            return self.cp_thw, self.cp_thh
        end
        local w, h = 64, 64
        if self.image ~= nil and self.image.GetSize ~= nil then
            local ok, pw, ph = pcall(self.image.GetSize, self.image)
            if ok and type(pw) == "number" and pw > 0 and type(ph) == "number" and ph > 0 then
                w, h = pw, ph
            end
        end
        self.cp_thw, self.cp_thh = w, h
        return w, h
    end

    -- Gaya Latar. Urutan dari belakang: alas krem (hanya saat dipakai) -> isian warna -> bayangan tepi -> ikon.
    local function EnsureBack(self)
        if self.cp_thfill ~= nil then
            return true
        end
        if thfail then
            return false
        end
        local w, h = SlotSize(self)
        local shades = {}
        local off = 0
        for i = 1, #EDGE_SHADE do
            local th, a = EDGE_SHADE[i][1], EDGE_SHADE[i][2]
            local defs = {
                { w - 2 * off, th, 0, h / 2 - off - th / 2 },
                { w - 2 * off, th, 0, -(h / 2 - off - th / 2) },
                { th, h - 2 * off - 2 * th, -(w / 2 - off - th / 2), 0 },
                { th, h - 2 * off - 2 * th, w / 2 - off - th / 2, 0 },
            }
            for j = 1, 4 do
                local img = MakeSpoilImage(self)
                if img == nil then
                    thfail = true
                    for k = 1, #shades do
                        shades[k]:Kill()
                    end
                    return false
                end
                local d = defs[j]
                img:MoveToBack()
                img:SetSize(d[1], d[2])
                img:SetPosition(d[3], d[4], 0)
                img:SetTint(SHADE_COL[1] / 255, SHADE_COL[2] / 255, SHADE_COL[3] / 255, a)
                shades[#shades + 1] = img
            end
            off = off + th
        end
        local fill = MakeSpoilImage(self)
        local base = MakeSpoilImage(self)
        if fill == nil or base == nil then
            thfail = true
            for k = 1, #shades do
                shades[k]:Kill()
            end
            if fill ~= nil then fill:Kill() end
            if base ~= nil then base:Kill() end
            return false
        end
        fill:MoveToBack()
        fill:SetSize(w, h)
        base:MoveToBack()
        base:SetSize(w, h)
        base:SetTint(EQUIP_BASE[1] / 255, EQUIP_BASE[2] / 255, EQUIP_BASE[3] / 255, 1)
        base:Hide()
        self.cp_thshades = shades
        self.cp_thfill = fill
        self.cp_thbase = base
        return true
    end

    -- Gaya Bingkai: garis tipis tepat di tepi slot (diam). Semua garis ada di dalam satu wadah supaya animasi cukup
    -- mengubah skala wadah (satu pemanggilan per langkah). Indeks 1-4 = garis berwarna, 5-8 = garis bayangan di dalamnya.
    local function EnsureFrame(self)
        if self.cp_thframe ~= nil then
            return true
        end
        if thfail then
            return false
        end
        local parent = self
        if Widget ~= nil then
            local ok, root = pcall(function()
                return self:AddChild(Widget("cp_thring"))
            end)
            if ok and root ~= nil then
                self.cp_thring = root
                parent = root
            end
        end
        local w, h = SlotSize(self)
        w, h = w + 2 * FRAME_OUT, h + 2 * FRAME_OUT
        local t = FRAME_THICK
        local defs = {
            { w, t, 0, h / 2 - t / 2 },
            { w, t, 0, -(h / 2 - t / 2) },
            { t, h - 2 * t, -(w / 2 - t / 2), 0 },
            { t, h - 2 * t, w / 2 - t / 2, 0 },
            { w - 2 * t, 1, 0, h / 2 - t - 0.5 },
            { w - 2 * t, 1, 0, -(h / 2 - t - 0.5) },
            { 1, h - 2 * t - 2, -(w / 2 - t - 0.5), 0 },
            { 1, h - 2 * t - 2, w / 2 - t - 0.5, 0 },
        }
        local parts = {}
        for i = 1, #defs do
            local img = MakeSpoilImage(parent)
            if img == nil then
                thfail = true
                for j = 1, #parts do
                    parts[j]:Kill()
                end
                return false
            end
            local d = defs[i]
            img:SetSize(d[1], d[2])
            img:SetPosition(d[3], d[4], 0)
            parts[i] = img
        end
        self.cp_thframe = parts
        return true
    end

    -- e (opsional) = warna garis dalam { r, g, b, alpha }; tanpa e garis dalam hitam transparan seperti biasa.
    local function ShowFrame(self, a, e)
        if not EnsureFrame(self) then
            return
        end
        local f = self.cp_thframe
        for i = 1, 4 do
            f[i]:SetTint(a[1] / 255, a[2] / 255, a[3] / 255, 0.95)
            f[i]:Show()
        end
        for i = 5, 8 do
            if e ~= nil then
                f[i]:SetTint(e[1] / 255, e[2] / 255, e[3] / 255, e[4] or 0.9)
            else
                f[i]:SetTint(0, 0, 0, 0.45)
            end
            f[i]:Show()
        end
    end

    local function HideFrame(self)
        if self.cp_thframe ~= nil then
            for i = 1, #self.cp_thframe do
                self.cp_thframe[i]:Hide()
            end
        end
    end

    local function HideBack(self)
        if self.cp_thfill ~= nil then
            self.cp_thfill:Hide()
            self.cp_thbase:Hide()
        end
        if self.cp_thshades ~= nil then
            for i = 1, #self.cp_thshades do
                self.cp_thshades[i]:Hide()
            end
        end
    end

    local function ShowBack(self, ci, eq, fills)
        if not EnsureBack(self) then
            return
        end
        local c = (fills or FILL)[ci]
        self.cp_thfill:SetTint(c[1] / 255, c[2] / 255, c[3] / 255, c[4])
        self.cp_thfill:Show()
        if eq then
            self.cp_thbase:Show()
        else
            self.cp_thbase:Hide()
        end
        for i = 1, #self.cp_thshades do
            self.cp_thshades[i]:Show()
        end
    end

    -- Animasi denyut bingkai ----------------------------------------------------
    local function StopPulseTask(self)
        if self.cp_thpulsetask ~= nil then
            self.cp_thpulsetask:Cancel()
            self.cp_thpulsetask = nil
        end
        if self.cp_thring ~= nil then
            self.cp_thring:SetScale(1, 1, 1)
        end
    end

    local function PulseTick(self)
        local root = self.cp_thring
        if root == nil then
            return
        end
        local ph = ((GetTime() - (self.cp_thpt0 or 0)) % PULSE_PERIOD) / PULSE_PERIOD
        local s = 1 + PULSE_AMP * math.abs(math.sin(math.pi * ph))   -- keluar-masuk terus menerus, memantul di tepi slot tanpa diam
        root:SetScale(s, s, 1)
        -- setelah pemanasan berhenti, denyut diselesaikan dulu sampai bingkai kembali ke tepi slot
        if not self.cp_thpulse and ph < (self.cp_thph or 0) then
            StopPulseTask(self)
        end
        self.cp_thph = ph
    end

    local function SetPulse(self, on)
        self.cp_thpulse = on
        if on and self.cp_thpulsetask == nil and self.cp_thring ~= nil and self.inst ~= nil then
            self.cp_thpt0 = GetTime()
            self.cp_thph = 0
            local ok, task = pcall(function()
                return self.inst:DoPeriodicTask(PULSE_DT, function()
                    PulseTick(self)
                end)
            end)
            if ok then
                self.cp_thpulsetask = task
            end
        end
    end

    -- ci: 1-4 = fase, 5 = patah / dipulihkan (slot dibiarkan bersih). Gaya 1 (teks berwarna) tidak menggambar apa pun.
    -- stone = true: ci adalah fase stone 1-5 (freeze..hot) dan memakai palet SP, bukan palet tools.
    local function Paint(self, ci, eq, stone)
        local key = ci * 2 + (eq and 1 or 0) + (stone and 20 or 0)
        if self.cp_thpaint == key then
            return
        end
        self.cp_thpaint = key
        if (ci == 5 and not stone) or (stone and ci == 3) or slotstyle == 1 then
            HideBack(self)
            HideFrame(self)
        elseif slotstyle == 2 then
            HideBack(self)
            if stone then
                ShowFrame(self, SP.accent[ci], SP.edge[ci])
            else
                ShowFrame(self, ACCENT[ci])
            end
        else
            HideFrame(self)
            ShowBack(self, ci, eq, stone and SP.fill or nil)
        end
    end

    -- Teks tunggal -----------------------------------------------------------------
    local function EnsureText(self)
        if self.cp_thL ~= nil then
            return true
        end
        if Text == nil then
            return false
        end
        local ok, L = pcall(function()
            local t = self:AddChild(Text(NUMBERFONT, 42))
            t:SetClickable(false)
            return t
        end)
        if not ok or L == nil then
            return false
        end
        self.cp_thL = L
        return true
    end

    local function Size(t)
        local ok, w, h = pcall(t.GetRegionSize, t)
        if ok and type(w) == "number" and w > 0 then
            return w, (type(h) == "number" and h > 0) and h or nil
        end
        return nil, nil
    end

    local function VisibleLen(s)
        local n = #s
        if DEG ~= "" and #s >= #DEG and string.sub(s, -#DEG) == DEG then
            n = n - #DEG + 1
        end
        return n
    end

    local function HideText(self)
        if self.cp_thL ~= nil then
            self.cp_thL:Hide()
        end
        self.cp_thkey = nil
    end

    local function HideAll(self)
        HideBack(self)
        HideFrame(self)
        StopPulseTask(self)
        self.cp_thpulse = false
        HideText(self)
        self.cp_thpaint = nil
        self.cp_thcol = nil
    end

    -- lcol: nomor 1-4 (warna NEON gaya teks berwarna) atau "white". dim = diredupkan.
    local function SetText(self, text, lcol, dim)
        if text == "" then
            HideText(self)
            return
        end
        if not EnsureText(self) then
            return
        end
        local L = self.cp_thL
        if text ~= self.cp_thkey then
            self.cp_thkey = text
            L:SetString(text)
            local w = Size(L) or (VisibleLen(text) * 21)
            local maxw = TXT_MAXW * (1 + (SIZE_FACTOR - 1) * 0.5)
            local s = math.min(TXT_BASE * SIZE_FACTOR, maxw / w)
            L:SetScale(s, s, 1)
            L:SetPosition(42 * TXT_XRATIO * s, (textpos == 2) and TXT_Y_TOP or TXT_Y_BOTTOM, 0)
        end
        local ckey = tostring(lcol) .. (dim and "d" or "")
        if self.cp_thcol ~= ckey then
            self.cp_thcol = ckey
            local c = (type(lcol) == "number") and NEON[lcol] or (type(lcol) == "table" and lcol) or WHITE
            L:SetColour(c[1] / 255, c[2] / 255, c[3] / 255, dim and DIM_ALPHA or 1)
        end
        L:Show()
    end

    local function StopTask(self)
        if self.cp_thtask ~= nil then
            self.cp_thtask:Cancel()
            self.cp_thtask = nil
        end
    end

    local function StartTask(self)
        if self.cp_thtask ~= nil or self.inst == nil then
            return
        end
        local ok, task = pcall(function()
            return self.inst:DoPeriodicTask(TICK, function()
                Safe(self)
            end)
        end)
        if ok then
            self.cp_thtask = task
        end
    end

    local function HideVanilla(self)
        pcall(HideVanillaMeter, self)
    end

    -- Satu pembaruan tampilan sebuah tile tools. Dipanggil dari event suhu, Refresh, SetPercent, dan tiap TICK detik.
    local function UpdateTool(self)
        local item = self.item
        self.cp_thtool = true
        if self.dragging then
            HideAll(self)
            return
        end
        local v = ToolTemp(item)
        if v == nil then
            HideAll(self)
            StopTask(self)
            return
        end

        local st = item.cp_th
        if st == nil then
            st = {}
            item.cp_th = st
        end
        Sample(st, v)

        local now = GetTime()
        local el = st.lastt ~= nil and (now - st.lastt) or 0
        local dir = st.dir or -1
        local broken = item:HasTag("broken")
        local rc = CoolRate(st)
        local est, parked = Estimate(st, v, rc)
        -- parkir di dekat batas patah: suhu berhenti turun, hitungan dianggap mendingin dan diredupkan
        local hover = (not broken) and v <= 3 and parked
        local cooling = (dir < 0) or hover
        local heating = (dir > 0) and el < HEAT_RECENT and not hover
        local tempstr = tostring(math.floor(v + 0.0001)) .. DEG

        -- fase dari ikon item (sinyal pasti dari server)
        local range = (not broken) and RangeFromImage(item) or nil
        if DEBUG and range ~= nil then
            if st.range ~= nil and st.range ~= range then
                Dbg("ikon", 30, tostring(item.prefab) .. " fase " .. st.range .. " -> " .. range .. " suhu="
                    .. string.format("%.2f", v) .. " perkiraan=" .. string.format("%.2f", est))
            end
            st.range = range
        end

        local text, ci, lcol, dim = "", 5, "white", false
        if broken then
            -- patah: teks hanya tampil sejak suhu naik (ada sumber panas) sampai BROKEN_SHOW detik setelah kenaikan terakhir
            local rising = st.lastup ~= nil and (now - st.lastup) <= BROKEN_SHOW
            if rising then
                if toolfmt == 2 then
                    text = tempstr
                else
                    local r = (st.rate ~= nil and st.rate > 0) and st.rate or HEAT_RATE_GUESS
                    text = Clock((B[4] - est) / r)   -- sisa detik sampai pulih, tanpa keterangan
                end
            end
        else
            ci = range or PhaseOf(est)
            lcol = (slotstyle == 1) and ci or "white"
            if slotstyle == 1 and ci == 1 and v <= NEON.freeze then
                lcol = 6   -- beku (dekat dasar suhu): putih es, jelas di atas ikon es
            end
            -- perkiraan dibatasi di dalam fase yang ditunjukkan ikon, supaya warna dan hitungan selalu cocok dengan ikon.
            -- cold berakhir di suhu 0 (patah di dasar suhu, FUMAROLETOOL_MINTEMP = 0).
            local lo = B[ci]
            if est < lo then
                est = lo
            elseif est > B[ci + 1] then
                est = B[ci + 1]
            end
            if toolfmt == 2 then
                text = tempstr
            else
                local secs = (est - lo) / (cooling and rc or RATE)
                if cooling and secs < 1 then secs = 1 end   -- selama belum patah, waktu tidak ditampilkan 0
                text = Clock(secs)
                dim = hover
            end
        end

        if DEBUG then
            local wt = TheWorld ~= nil and TheWorld.state ~= nil and TheWorld.state.temperature or nil
            if broken then
                if st.wasbroken == false then
                    Dbg("patah", 20, tostring(item.prefab) .. " suhu=" .. string.format("%.2f", v) .. " sejak-angka-berganti="
                        .. string.format("%.1f", el) .. "s perkiraan=" .. string.format("%.2f", est) .. " suhu-dunia=" .. tostring(wt))
                end
                st.wasbroken = true
            else
                st.wasbroken = false
                if hover and not st.hoverlog then
                    st.hoverlog = true
                    Dbg("parkir", 20, tostring(item.prefab) .. " suhu=" .. string.format("%.2f", v) .. " diam="
                        .. string.format("%.1f", el) .. "s suhu-dunia=" .. tostring(wt))
                elseif not hover then
                    st.hoverlog = false
                end
                if v <= 22 and now - (st.monat or 0) >= 2 then
                    st.monat = now
                    Dbg("pantau", 75, tostring(item.prefab) .. " suhu=" .. string.format("%.2f", v) .. " perkiraan="
                        .. string.format("%.2f", est) .. " arah=" .. tostring(dir) .. " diam=" .. string.format("%.1f", el)
                        .. "s laju=" .. string.format("%.3f", rc) .. " parkir=" .. tostring(hover) .. " tag-patah=" .. tostring(broken))
                end
            end
        end

        Paint(self, ci, IsEquipped(item))
        SetPulse(self, slotstyle == 2 and ci ~= 5 and heating)
        SetText(self, text, lcol, dim)
        HideVanilla(self)
        StartTask(self)   -- dibaca ulang tiap TICK detik: menggerakkan hitung mundur dan memulihkan tampilan setelah di-drag
    end

    ------------------------------------------------------------------
    -- THERMAL STONE (heatrock)
    --
    -- Suhu asli stone tidak sampai ke client, jadi suhunya DIPERKIRAKAN dengan meniru rumus game
    -- (components/temperature.lua dan prefabs/heatrock.lua), lalu dikoreksi tiap game mengganti fase ikonnya:
    --   * Fase 1 (beku) .. 5 (panas) dibaca dari ikon/animasi stone. Batas fase = suhu sekitar + {-30,-10,10,30};
    --     saat stone melewati batas, suhunya PASTI sama dengan batas itu.
    --   * Di antara dua batas, suhu bergerak mengikuti rumus game: tiap sumber panas/dingin di sekitar (radius 10,
    --     pelemahan 1 - jarak^2/100) menambah suku ke delta; laju dibatasi (beda di bawah/atas 35 derajat).
    --   * Skala laju dipelajari sendiri dari lintasan fase yang bersih (menangani server yang jalan lebih cepat).
    --
    -- Opsi "ThermoStoneFormat": 1 = suhu perkiraan ("~58"), 2 = hitung mundur sampai fase netral ("2:30" / "50s").
    --   Hitung mundur: fase hot/warm = waktu sampai turun ke netral bila dilepas dari sumber panas;
    --   fase cold/freeze = waktu sampai naik ke netral bila dilepas dari sumber dingin; netral stabil = "~".
    -- Sumber panas/dingin dan nilai panasnya: tabel SRC di bawah (nilai dari file prefab game).
    -- Seluruh variabel dibungkus satu fungsi supaya tidak memakan jatah 200 variabel lokal fungsi induknya.
    ------------------------------------------------------------------
    local UpdateStone = (function()
        ----------------------------------------------------------------
        -- Pengaturan
        ----------------------------------------------------------------
        local CFG = {
            RANGE = 10,       -- radius cari sumber panas/dingin (= ZERO_DISTANCE di temperature.lua)
            SCAN = 1,         -- detik: jeda pencarian sumber per stone
            GAP = 20,         -- detik: tidak dipantau lebih lama dari ini = riwayat laju dibuang
            TAU = 1.5,        -- detik: kehalusan angka suhu tampil
            DMAX = 6,         -- derajat/detik: laju maksimum perubahan angka suhu tampil
            TSMIN = 0.3,      -- batas skala laju hasil belajar
            TSMAX = 8,
            TICK = 0.25,      -- detik: jeda pembaruan tile stone (hitung mundur 1 detik demi 1 detik)
            SNAP = 30,        -- hitung mundur: selisih lebih dari ini detik = ikut prediksi langsung (ganti fase/sumber)
            UP = 3,           -- hitung mundur: boleh naik secepat ini (detik per detik) saat stone dipanaskan
            DN = 0.5,         -- hitung mundur: koreksi turun ekstra (di atas turun 1 detik per detik)
            DEAD = 1.0,       -- hitung mundur: selisih kecil (di bawah ini, detik) diabaikan supaya tidak goyang
            IDLE = "~",       -- tampil di fase netral yang stabil
            USELOCAL = true,  -- pakai GetLocalTemperature / GetTemperatureAtXZ milik game bila ada
            DEBUG = WDC.logmode == 2,    -- aktif lewat pengaturan modinfo "Debug Log" = Thermal Stone: log diagnostik stone ke client_log.txt
        }

        local fmt = GMCD("ThermoStoneFormat")     -- 1 = suhu, 2 = hitung mundur
        local timemode = (fmt == 2 or fmt == 3 or type(fmt) ~= "number")   -- (3 = nilai lama untuk "waktu"); awal = waktu

        local STONE_REL = { -30, -10, 10, 30 }    -- batas fase relatif terhadap suhu sekitar (heatrock.lua)
        -- warna teks per fase: freeze, cold, netral, warm, hot
        local COLORS = { { 175, 228, 250 }, { 120, 225, 255 }, { 215, 215, 215 }, { 255, 245, 150 }, { 255, 165, 75 } }
        local PAINT = { 1, 1, 2, 3, 4 }           -- fase -> warna bingkai/latar (palet tools)
        -- Warna teks hitung mundur saat stone NETRAL: campuran abu netral + warna fase tujuan (hanya gaya 1).
        -- Angka 0.5 = kekuatan warna: makin besar makin pekat, makin kecil makin dekat ke abu.
        local NCOL = (function()
            local k = 0.5
            local function mix(a, b, k)
                return {
                    math.floor(a[1] + (b[1] - a[1]) * k + 0.5),
                    math.floor(a[2] + (b[2] - a[2]) * k + 0.5),
                    math.floor(a[3] + (b[3] - a[3]) * k + 0.5),
                }
            end
            return { warm = mix(COLORS[3], COLORS[4], 0.9), cold = mix(COLORS[3], COLORS[2], 0.5) }
        end)()
        local STONE_MIN = type(TUNING.MIN_ENTITY_TEMP) == "number" and TUNING.MIN_ENTITY_TEMP or -20
        local STONE_MAX = type(TUNING.MAX_ENTITY_TEMP) == "number" and TUNING.MAX_ENTITY_TEMP or 90
        local scale = { up = 1, dn = 1 }          -- skala laju memanas / mendingin (dipelajari otomatis)

        -- Nilai panas tiap sumber (dari file prefab game). h = nilai tetap; lv = nilai per animasi (level api);
        -- d = bawaan kalau animasi tak terbaca; cold = pendingin (endothermic); ctl = cek juga "_controlled_burn".
        local SRC = {
            dragonflyfurnace = { h = 115 },
            saladfurnace = { h = 115 },
            stafflight = { h = 100 },
            emberlight = { h = 100 },
            staffcoldlight = { h = -100, cold = true },
            staffcoldlightfx = { h = -100, cold = true },
            lava_pond = { h = 500 },
            lavae_pet = { d = 100, fn = function(e)
                -- lapar Lavae dibaca dari radius cahayanya (di game: radius = 0.33 + 0.67 x lapar); panas = 15 + 85 x lapar
                local L = e.Light
                if L == nil or L.GetRadius == nil then
                    return nil
                end
                local ok, r = pcall(L.GetRadius, L)
                if not ok or type(r) ~= "number" then
                    return nil
                end
                local p = (r - 0.33) / 0.67
                if p < 0 then p = 0 elseif p > 1 then p = 1 end
                local hv = 15 + 85 * p
                if CFG.DEBUG then
                    local now = GetTime()
                    if e.cp_lhl == nil or now - e.cp_lhl >= 5 then
                        e.cp_lhl = now
                        print("[Item Status Display] stone: lavae lapar~" .. string.format("%.2f", p) .. " panas=" .. string.format("%.1f", hv))
                    end
                end
                return hv
            end },
            character_fire_flicker = { h = 65 },
            campfirefire = { lv = { level1 = 70, level2 = 85, level3 = 100, level4 = 115 }, d = 100 },
            portable_campfirefire = { lv = { level1 = 70, level1a = 77.5, level2 = 85 }, d = 77.5 },
            fire = { lv = { level1 = 30, level2 = 70, level3 = 120, level4 = 200, level5 = 240 }, d = 120, ctl = true },
            character_fire = { lv = { loop_small = 50, loop_med = 65, loop_large = 80 }, d = 65, ctl = true },
            lavalight = { lv = { loop_small = 50, loop_med = 65, loop_large = 100 }, d = 65 },
            coldfirefire = { lv = { level1_redux = -10, level2_redux = -20, level3_redux = -30, level4_redux = -40 },
                d = -25, cold = true },
        }
        local seen = {}   -- prefab sumber tak dikenal yang sudah dilaporkan (hanya bila CFG.DEBUG)

        ----------------------------------------------------------------
        -- Alat kecil
        ----------------------------------------------------------------
        local function Tn(k, d)
            local v = TUNING[k]
            if type(v) == "number" then
                return v
            end
            return d
        end

        local function Rnd(x)
            return math.floor(x + 0.5)
        end

        local function Log(msg)
            if CFG.DEBUG then
                print("[Item Status Display] stone: " .. msg)
            end
        end
        -- DIAGNOSTIK sementara: cek cara membaca lapar Lavae dari client (hanya log, 1x tiap 5 detik per Lavae)
        function CFG.ProbeLavae(e)
            local now = GetTime()
            if e.cp_probe_t ~= nil and now - e.cp_probe_t < 5 then
                return
            end
            e.cp_probe_t = now
            local parts = {}
            local function add(k, v)
                parts[#parts + 1] = k .. "=" .. tostring(v)
            end
            -- 1) komponen asli (hanya ada bila server satu proses dengan client)
            local c = e.components
            local hg = c ~= nil and c.hunger or nil
            if hg ~= nil and hg.GetPercent ~= nil then
                local ok, v = pcall(hg.GetPercent, hg)
                add("hunger_asli", ok and v or "error")
            else
                add("hunger_asli", "tidak ada")
            end
            local ht = c ~= nil and c.heater or nil
            add("heater_heat_asli", ht ~= nil and ht.heat or "tidak ada")
            -- 2) replica hunger
            local rp = e.replica ~= nil and e.replica.hunger or nil
            if rp ~= nil and rp.GetPercent ~= nil then
                local ok, v = pcall(rp.GetPercent, rp)
                add("hunger_replica", ok and v or "error")
            else
                add("hunger_replica", "tidak ada")
            end
            -- 3) cahaya
            local L = e.Light
            if L == nil then
                add("light", "tidak ada")
            else
                local names = { "GetRadius", "GetCalculatedRadius", "GetIntensity", "GetFalloff" }
                for i = 1, #names do
                    local n = names[i]
                    local okf, f = pcall(function() return L[n] end)
                    if okf and type(f) == "function" then
                        local ok, v = pcall(f, L)
                        if ok and type(v) == "number" then
                            add(n, string.format("%.3f", v))
                        else
                            add(n, "error/bukan angka")
                        end
                    else
                        add(n, "tidak ada")
                    end
                end
            end
            Log("PROBE lavae_pet: " .. table.concat(parts, " | "))
        end

        ----------------------------------------------------------------
        -- Fase stone (1 beku .. 5 panas) dan suhu asli (bila terbaca)
        ----------------------------------------------------------------
        local function StoneLevelOfTemp(v, a)
            local lv = 1
            for i = 1, 4 do
                if v > a + STONE_REL[i] then lv = i + 1 end
            end
            return lv
        end

        -- Suhu asli: hanya bila server satu proses dengan client (komponen temperature terbaca).
        local function StoneExact(item)
            local c = item.components
            local tp = c ~= nil and c.temperature or nil
            if tp ~= nil and tp.GetCurrent ~= nil then
                local ok, v = pcall(tp.GetCurrent, tp)
                if ok and type(v) == "number" then
                    return v
                end
            end
            if item:HasTag("inventoryitemtemperature") then
                return ToolTemp(item)
            end
            return nil
        end

        -- Fase 1-5: field server, nama gambar (heat_rock1..5 atau skin..1-5), atau nama animasi "1".."5".
        local function StoneLevel(self, item)
            local r = item.currentTempRange
            if type(r) == "number" and r >= 1 and r <= 5 then
                return math.floor(r)
            end
            local tex = nil
            local rep = item.replica ~= nil and item.replica.inventoryitem or nil
            if rep ~= nil and rep.GetImage ~= nil then
                local ok, v = pcall(rep.GetImage, rep)
                if ok then tex = v end
            end
            local base = (item.prefab == "dumbbell_heat") and "dumbbell_heat" or "heat_rock"   -- awalan nama gambar fase
            for pass = 1, 2 do
                if type(tex) == "string" then
                    local n = tonumber(string.match(tex, "(%d)%.tex$") or string.match(tex, "(%d)$"))
                    if n ~= nil and n >= 1 and n <= 5 then
                        return n
                    end
                elseif type(tex) == "number" and type(hash) == "function" then
                    for i = 1, 5 do
                        if tex == hash(base .. i .. ".tex") or tex == hash(base .. i) then
                            return i
                        end
                    end
                end
                if pass == 1 then
                    tex = self.image ~= nil and self.image.texture or nil
                end
            end
            local as = item.AnimState
            if as ~= nil and as.IsCurrentAnimation ~= nil then
                for i = 1, 5 do
                    local ok, v = pcall(as.IsCurrentAnimation, as, tostring(i))
                    if ok and v then
                        return i
                    end
                end
            end
            return nil
        end

        -- Rentang suhu sebuah fase, dijepit ke batas suhu entitas.
        local function StoneBounds(level, a)
            local lo = (level > 1) and (a + STONE_REL[level - 1]) or STONE_MIN
            local hi = (level < 5) and (a + STONE_REL[level]) or STONE_MAX
            if lo < STONE_MIN then lo = STONE_MIN end
            if hi > STONE_MAX then hi = STONE_MAX end
            if hi < lo then hi = lo end
            return lo, hi
        end

        ----------------------------------------------------------------
        -- Lingkungan stone: wadah, basah, sumber panas/dingin di sekitar
        ----------------------------------------------------------------
        -- Wadah tempat stone berada (dari slot tile): pemain / peti / Ice Box / Snow Chester.
        local function StoneHolder(self, item)
            local slot = self.parent
            local cont = slot ~= nil and slot.container or nil
            local ce = cont ~= nil and cont.inst or nil
            if ce ~= nil and ce.HasTag ~= nil and ce.Transform ~= nil then
                return ce
            end
            local rep = item.replica ~= nil and item.replica.inventoryitem or nil
            if rep ~= nil and rep.GetGrandOwner ~= nil then
                local ok, o = pcall(rep.GetGrandOwner, rep)
                if ok and o ~= nil and o.HasTag ~= nil and o.Transform ~= nil then
                    return o
                end
            end
            return nil
        end

        local function StoneWet(item)
            local ok, w = pcall(function() return item:GetIsWet() end)
            if ok and w then
                return true
            end
            local rep = item.replica ~= nil and item.replica.inventoryitem or nil
            if rep ~= nil and rep.IsWet ~= nil then
                local ok2, w2 = pcall(rep.IsWet, rep)
                if ok2 and w2 then
                    return true
                end
            end
            return false
        end

        -- Nilai panas sebuah sumber (level api dibaca dari animasi yang sedang main, di-cache 1 detik per sumber).
        local function StoneHeat(e, def)
            local now = GetTime()
            if e.cp_ht ~= nil and now - e.cp_ht < 1 then
                return e.cp_hv
            end
            local h = def.h
            if h == nil and def.fn ~= nil then
                local okf, fv = pcall(def.fn, e)
                if okf and type(fv) == "number" then
                    h = fv
                end
            end
            if h == nil then
                local as = e.AnimState
                if as ~= nil and as.IsCurrentAnimation ~= nil and def.lv ~= nil then
                    for name, v in pairs(def.lv) do
                        local ok, is = pcall(as.IsCurrentAnimation, as, name)
                        if not (ok and is) and def.ctl then
                            ok, is = pcall(as.IsCurrentAnimation, as, name .. "_controlled_burn")
                        end
                        if ok and is then
                            h = v
                            break
                        end
                    end
                end
                if h == nil then
                    h = def.d
                end
            end
            e.cp_hv, e.cp_ht = h, now
            return h
        end

        -- Lingkungan stone: basah, di lemari es, dan daftar suku panas/dingin dari sumber sekitar (1x per detik per stone).
        local function StoneEnv(self, item)
            local now = GetTime()
            local c = item.cp_env
            if c ~= nil and now - c.t < CFG.SCAN then
                return c
            end
            if c == nil then
                c = { exo = {}, endo = {} }
                item.cp_env = c
            end
            c.t, c.nexo, c.nendo, c.fridge, c.lowcool = now, 0, 0, false, false
            c.wet = StoneWet(item)

            local holder = StoneHolder(self, item)
            if holder ~= nil and holder ~= ThePlayer then
                if CFG.DEBUG and item.cp_holdlog ~= holder.prefab then
                    item.cp_holdlog = holder.prefab
                    Log("wadah: " .. tostring(holder.prefab) .. " fridge=" .. tostring(holder:HasTag("fridge"))
                        .. " nocool=" .. tostring(holder:HasTag("nocool")) .. " lowcool=" .. tostring(holder:HasTag("lowcool")))
                end
                if holder:HasTag("fridge") and not holder:HasTag("nocool") then
                    c.fridge = true
                    c.lowcool = holder:HasTag("lowcool")
                    return c
                end
            end

            local base = holder or ThePlayer
            if base == nil or base.Transform == nil then
                return c
            end
            local x, y, z = base.Transform:GetWorldPosition()
            -- lava_pond tidak punya tag HASHEATER di sisi client, tapi punya tag "lava"
            local ents = TheSim:FindEntities(x, y, z, CFG.RANGE, nil, { "INLIMBO", "heatrock", "player" }, { "HASHEATER", "lava" })
            local r2 = CFG.RANGE * CFG.RANGE
            local over = Tn("OVERHEAT_TEMP", 70)
            local pen = Tn("WET_HEAT_FACTOR_PENALTY", 0.5)
            for i = 1, #ents do
                local e = ents[i]
                local pf = e.prefab or ""
                local def = SRC[pf]
                if def == nil and (pf == "hotspring" or pf == "hermithotspring") then
                    local hs = TUNING.HOTSPRING_HEAT
                    def = { h = (type(hs) == "table" and type(hs.PASSIVE) == "number") and hs.PASSIVE or 0 }
                end
                if def ~= nil then
                    local h = StoneHeat(e, def)
                    if h ~= nil and h ~= 0 then
                        local f = 1 - e:GetDistanceSqToPoint(x, y, z) / r2
                        if f > 0 then
                            if c.wet then
                                if h > 0 then
                                    f = f * pen
                                elseif pen ~= 0 then
                                    f = f / pen
                                end
                            end
                            if def.cold then
                                local n = c.nendo + 1
                                c.nendo = n
                                c.endo[n] = (h - over) * f + over
                            else
                                local n = c.nexo + 1
                                c.nexo = n
                                c.exo[n] = h * f
                            end
                        end
                    end
                elseif CFG.DEBUG and not seen[pf] then
                    seen[pf] = true
                    Log("sumber tak dikenal: " .. pf)
                end
            end
            return c
        end

        ----------------------------------------------------------------
        -- Fisika: delta, suhu keseimbangan, batas laju (mengikuti temperature.lua)
        ----------------------------------------------------------------
        -- delta seperti di Temperature:OnUpdate: suhu sekitar + suku tiap pemanas/pendingin.
        local function StoneDelta(T, A, env)
            local d = A - T
            for i = 1, env.nexo do
                local w = env.exo[i]
                if w > T then
                    d = d + w - T
                end
            end
            for i = 1, env.nendo do
                local cc = env.endo[i]
                if cc < T then
                    d = d + cc - T
                end
            end
            return d
        end

        -- Suhu keseimbangan: delta(T) = 0 (delta selalu menurun terhadap T, jadi cukup bagi dua).
        local function StoneTeq(A, env, floor0)
            if StoneDelta(STONE_MAX, A, env) >= 0 then
                return STONE_MAX
            end
            if StoneDelta(floor0, A, env) <= 0 then
                return floor0
            end
            local l, h = floor0, STONE_MAX
            for i = 1, 24 do
                local m = (l + h) / 2
                if StoneDelta(m, A, env) > 0 then l = m else h = m end
            end
            return (l + h) / 2
        end

        -- Batas laju (derajat/detik): memanas, mendingin. Mengikuti cabang di temperature.lua.
        local function StoneCaps(T, A)
            local SEGT = Tn("SEG_TIME", 30)
            local WARM = Tn("WARM_DEGREES_PER_SEC", 1)
            local THAW = Tn("THAW_DEGREES_PER_SEC", 2)
            local ins = Tn("INSULATION_MED", 180)
            if A >= Tn("STARTING_TEMP", 35) then
                local summer = ins
                if TheWorld ~= nil and TheWorld.state ~= nil and not TheWorld:HasTag("cave") then
                    if TheWorld.state.isdusk then
                        summer = summer + Tn("DUSK_INSULATION_BONUS", 0)
                    elseif TheWorld.state.isnight then
                        summer = summer + Tn("NIGHT_INSULATION_BONUS", 0)
                    end
                end
                return SEGT / (SEGT + summer), (T >= Tn("OVERHEAT_TEMP", 70)) and THAW or WARM
            end
            return (T <= 0) and THAW or WARM, SEGT / (SEGT + ins)
        end

        local function StonePaused()
            local ok, p = pcall(function()
                return TheNet ~= nil and TheNet.IsServerPaused ~= nil and TheNet:IsServerPaused()
            end)
            return ok and p == true
        end

        -- Suhu untuk stone: game pakai GetLocalTemperature(stone) untuk fase, GetTemperatureAtXZ(x,z) untuk laju.
        -- Mengembalikan suhu untuk fase (aL) dan untuk laju (aR); nil bila suhu dunia tak terbaca.
        local function StoneAmb(item)
            local ws = TheWorld ~= nil and TheWorld.state or nil
            local w = ws ~= nil and ws.temperature or nil
            if type(w) ~= "number" then
                return nil, nil
            end
            local aL, aR = w, w
            if CFG.USELOCAL then
                if type(GetLocalTemperature) == "function" then
                    local ok, v = pcall(GetLocalTemperature, item)
                    if ok and type(v) == "number" and math.abs(v - w) < 40 then
                        aL = v
                    end
                end
                local p = ThePlayer
                if type(GetTemperatureAtXZ) == "function" and p ~= nil and p.Transform ~= nil then
                    local x, y, z = p.Transform:GetWorldPosition()
                    local ok, v = pcall(GetTemperatureAtXZ, x, z)
                    if ok and type(v) == "number" and math.abs(v - w) < 40 then
                        aR = v
                    end
                end
            end
            if item.cp_aLcur ~= nil and math.abs(aL - item.cp_aLcur) > 1.5 then
                item.cp_ajump = GetTime()   -- suhu dunia loncat (ganti musim/waktu lewat TMI)
            end
            item.cp_aLcur = aL
            return aL, aR
        end

        -- Maju dt detik menuju suhu keseimbangan Teq (laju dipotong batas laju x skala hasil belajar).
        local function StoneAdvance(T, dt, A, env, Teq, floor0)
            if env.fridge then
                T = T - (env.lowcool and 0.5 or 1) * Tn("WARM_DEGREES_PER_SEC", 1) * dt * scale.dn
                if T < floor0 then T = floor0 end
                return T
            end
            local left = dt
            while left > 0 do
                local h = (left > 1) and ((left > 100) and 5 or 1) or left
                if h > left then h = left end
                left = left - h
                local hc, cc = StoneCaps(T, A)
                if Teq > T then
                    T = math.min(Teq, T + hc * h * scale.up)
                elseif Teq < T then
                    T = math.max(Teq, T - cc * h * scale.dn)
                end
            end
            return T
        end

        ----------------------------------------------------------------
        -- Pelacak suhu: model yang dikoreksi tiap stone melewati batas fase
        ----------------------------------------------------------------
        -- Mengembalikan angka suhu tampil (halus) dan tabel status stone (st.T = suhu perkiraan di dalam fase sekarang).
        local function StoneTrack(item, level, aL, aR, env)
            local st = item.cp_stone
            if st == nil then
                st = {}
                item.cp_stone = st
            end
            local now = GetTime()
            local lo, hi = StoneBounds(level, aL)
            local floor0 = STONE_MIN
            if env.fridge then
                floor0 = math.max(STONE_MIN, math.min(0, aR))
            end
            local Teq = env.fridge and floor0 or StoneTeq(aR, env, STONE_MIN)
            st.Teq = Teq
            local sig = (env.fridge and "F" or "N") .. ((env.nexo > 0) and "h" or "") .. ((env.nendo > 0) and "c" or "") .. (env.wet and "w" or "")
            local h35 = aR >= Tn("STARTING_TEMP", 35)
            local over = Tn("OVERHEAT_TEMP", 70)

            if st.U == nil then
                -- pertama kali dilihat: dekat sumber, stone cenderung menuju keseimbangan; selain itu tengah fase
                local T0 = (lo + hi) / 2
                if env.nexo + env.nendo > 0 or env.fridge then
                    if Teq >= lo and Teq <= hi then
                        T0 = Teq
                    end
                elseif level == 1 and item.prefab ~= "dumbbell_heat" then   -- stone baru/spawn mulai dari STARTING_TEMP (35); thermbell mulai dari suhu dunia
                    T0 = math.max(lo, math.min(hi, Tn("STARTING_TEMP", 35)))
                end
                st.U, st.T, st.D = T0, T0, T0
                st.lv, st.t, st.td = level, now, now
            else
                local dt = now - st.t
                if dt < 0 then dt = 0 end
                if StonePaused() then
                    dt = 0          -- server di-pause: stone tidak berubah
                    st.an = nil
                end
                if st.an ~= nil and (st.an.sig ~= sig or st.an.h35 ~= h35) then
                    st.an.bad = true   -- kondisi berubah di tengah lintasan: jangan dipakai belajar
                end
                local jumped = item.cp_ajump ~= nil and now - item.cp_ajump < 6
                local step = level - st.lv
                if (step == 1 or step == -1) and dt <= CFG.GAP then
                    -- tepat melewati batas fase: suhu = batas itu (pasti)
                    local Up = st.U
                    if dt > 0 then
                        Up = StoneAdvance(st.U, dt, aR, env, Teq, floor0)   -- posisi model sebelum dikoreksi
                    end
                    local edge = (step > 0) and (level - 1) or level
                    local E = aL + STONE_REL[edge]
                    if E < STONE_MIN then E = STONE_MIN elseif E > STONE_MAX then E = STONE_MAX end

                    -- belajar: bandingkan jarak yang ditempuh model dengan kenyataan di lintasan fase yang bersih
                    local an = st.an
                    if an ~= nil and not an.bad and an.dir == step and an.lv == st.lv and not jumped then
                        local dtm = now - an.t
                        local W = math.abs(E - an.T)
                        local prog = (step > 0) and (Up - an.T) or (an.T - Up)
                        local capLimited = (step > 0 and Teq > E + 1) or (step < 0 and Teq < E - 1)
                        if dtm >= 10 and W >= 8 and prog > 0.05 * W and math.min(an.T, E) > 0
                            and math.max(an.T, E) < over and capLimited then
                            local f = W / prog   -- > 1: model lebih lambat dari kenyataan
                            if f < 0.25 then f = 0.25 elseif f > 4 then f = 4 end
                            local ts = ((step > 0) and scale.up or scale.dn) * f
                            if ts < CFG.TSMIN then ts = CFG.TSMIN elseif ts > CFG.TSMAX then ts = CFG.TSMAX end
                            scale.up, scale.dn = ts, ts
                            if CFG.DEBUG then
                                Log("lintasan " .. ((step > 0) and "naik" or "turun") .. ": waktu=" .. string.format("%.1f", dtm)
                                    .. " jarak=" .. string.format("%.1f", W) .. " model=" .. string.format("%.1f", prog)
                                    .. " skala=" .. string.format("%.2f", ts))
                            end
                        end
                    end
                    st.an = { T = E, t = now, dir = step, lv = level, sig = sig, h35 = h35 }
                    if jumped then
                        -- suhu dunia baru saja loncat (ganti musim/waktu lewat TMI): fase berubah karena batasnya bergeser,
                        -- bukan karena stone melewatinya. Pertahankan suhu model (dijepit ke fase baru).
                        st.U = math.max(lo, math.min(hi, Up))
                        st.an = nil
                    else
                        st.U = E
                    end
                else
                    if dt > CFG.GAP or step ~= 0 then
                        st.an = nil    -- lama tidak dipantau / loncat banyak fase: riwayat tidak valid
                    end
                    if dt > 0 then
                        st.U = StoneAdvance(st.U, math.min(dt, 900), aR, env, Teq, floor0)
                    end
                    if step ~= 0 then
                        st.U = math.max(lo, math.min(hi, st.U))
                    end
                end
                st.lv, st.t = level, now
            end

            -- model boleh sedikit melewati batas fase (supaya terlalu cepat/lambatnya kelihatan), tapi tidak jauh
            local w2 = math.max(hi - lo, 10)
            if st.U < lo - w2 then st.U = lo - w2 elseif st.U > hi + w2 then st.U = hi + w2 end
            st.T = math.max(lo, math.min(hi, st.U))   -- yang ditampilkan selalu di dalam fase sekarang

            -- angka tampil meluncur halus ke T, dibatasi DMAX derajat/detik
            local dtd = now - st.td
            st.td = now
            if dtd > 0 then
                local mv = (st.T - st.D) * (1 - math.exp(-dtd / CFG.TAU))
                local lim = CFG.DMAX * dtd
                if mv > lim then mv = lim elseif mv < -lim then mv = -lim end
                st.D = st.D + mv
            end
            if math.abs(st.T - st.D) < 0.05 then
                st.D = st.T
            end
            if st.D < lo then st.D = lo elseif st.D > hi then st.D = hi end
            return st.D, st
        end

        ----------------------------------------------------------------
        -- Hitung mundur sampai fase netral
        ----------------------------------------------------------------
        -- Lingkungan khusus arah: "cool" = tanpa sumber panas (sumber dingin tetap), "heat" = tanpa sumber dingin.
        local function StoneEnvMode(item, env, mode)
            local ce = item.cp_envmode
            if ce == nil then
                ce = {}
                item.cp_envmode = ce
            end
            ce.fridge, ce.lowcool, ce.wet = env.fridge, env.lowcool, env.wet
            ce.exo, ce.endo = env.exo, env.endo
            if mode == "cool" then
                ce.nexo, ce.nendo = 0, env.nendo
            elseif mode == "heat" then
                ce.nexo, ce.nendo = env.nexo, 0
            else
                ce.nexo, ce.nendo = env.nexo, env.nendo
            end
            return ce
        end

        -- Lingkungan "di luar wadah, tanpa sumber": dipakai untuk stone dingin yang ada di lemari es.
        local function StoneEnvOpen(item, env)
            local ce = item.cp_envopen
            if ce == nil then
                ce = { exo = {}, endo = {}, nexo = 0, nendo = 0, fridge = false, lowcool = false }
                item.cp_envopen = ce
            end
            ce.wet = env.wet
            return ce
        end

        -- Detik sampai suhu stone melewati batas fase idx (STONE_REL[idx]); down = menuju suhu lebih rendah.
        -- nil = tidak akan tercapai dalam 1 jam (stone berhenti di keseimbangan).
        local function StoneETA(T, idx, down, aL, aR, env)
            local E = aL + STONE_REL[idx]
            if env.fridge then
                if not down then return nil end
                local r = (env.lowcool and 0.5 or 1) * Tn("WARM_DEGREES_PER_SEC", 1) * scale.dn
                local floor0 = math.max(STONE_MIN, math.min(0, aR))
                if T <= E then return 0 end
                if E < floor0 or r <= 0 then return nil end
                return (T - E) / r
            end
            if E < STONE_MIN - 0.5 or E >= STONE_MAX then
                return nil   -- batas fase mustahil dicapai (stone di antara -20 dan 90)
            end
            local x, t = T, 0
            for i = 1, 500 do
                local gap = down and (x - E) or (E - x)
                if gap <= 0 then
                    return t
                end
                local d = StoneDelta(x, aR, env)
                local hc, cc = StoneCaps(x, aR)
                local r
                if down then
                    if d >= 0 then return nil end
                    r = math.min(-d, cc) * scale.dn
                else
                    if d <= 0 then return nil end
                    r = math.min(d, hc) * scale.up
                end
                if r < 0.0005 then
                    return nil
                end
                local h = gap / (r * 6)
                if h < 0.5 then h = 0.5 elseif h > 20 then h = 20 end
                local x2 = down and (x - r * h) or (x + r * h)
                local gap2 = down and (x2 - E) or (E - x2)
                if gap2 <= 0 then
                    return t + h * gap / (gap - gap2)   -- lewat di dalam langkah ini
                end
                x = x2
                t = t + h
                if t > 3600 then
                    return nil
                end
            end
            return nil
        end

        -- Hitungan mentah (detik) menuju fase netral:
        --   hot/warm    : turun ke netral kalau dilepas dari sumber panas
        --   cold/freeze : naik ke netral kalau dilepas dari sumber dingin
        --   netral      : hanya bila ada sumber yang akan membawa stone keluar dari fase netral
        local function StoneTarget(item, st, level, aL, aR, env)
            local T = st.T
            if T == nil then
                return nil
            end
            if env.fridge then
                if level >= 3 then
                    return StoneETA(T, (level >= 4) and 3 or 2, true, aL, aR, env)   -- didinginkan lemari es
                end
                -- stone dingin di lemari: sampai netral kalau dikeluarkan sekarang
                return StoneETA(T, 2, false, aL, aR, StoneEnvOpen(item, env))
            end
            if level >= 4 then
                return StoneETA(T, 3, true, aL, aR, StoneEnvMode(item, env, "cool"))
            elseif level <= 2 then
                return StoneETA(T, 2, false, aL, aR, StoneEnvMode(item, env, "heat"))
            end
            local Teq = st.Teq
            if Teq == nil then
                return nil
            end
            if Teq < aL + STONE_REL[2] then
                return StoneETA(T, 2, true, aL, aR, StoneEnvMode(item, env, "full"))
            elseif Teq > aL + STONE_REL[3] then
                return StoneETA(T, 3, false, aL, aR, StoneEnvMode(item, env, "full"))
            end
            return nil
        end
        -- Hitungan tampil (versi filter): melacak SISA waktu hasil prediksi dengan filter alpha-beta.
        -- Laju ikut dipelajari: turun (-1 detik per detik) saat didinginkan, 0 saat stone seimbang di dekat sumber,
        -- naik saat stone dipanaskan. Dengan begitu angka tidak lagi bergerigi.
        local function StoneCountdown2(st, group, now)
            local eta, ts = st.eta, st.etat
            if eta == nil or ts == nil then
                st.cdr = nil
                return nil
            end
            if st.cdr == nil or st.dlgrp ~= group or now - (st.cdt or now) > 5 then
                st.cdr, st.cds, st.cdt, st.cdn = eta, -1, ts, nil
            elseif ts ~= st.cdt then
                local dt = ts - st.cdt
                local pred = st.cdr + st.cds * dt
                local err = eta - pred
                if math.abs(err) > CFG.SNAP then
                    st.cdr, st.cds, st.cdn = eta, 0, nil
                else
                    st.cdr = pred + 0.6 * err
                    if dt >= 0.5 then
                        local sl = st.cds + 0.25 * err / dt
                        if sl < -4 then sl = -4 elseif sl > 8 then sl = 8 end
                        st.cds = sl
                    end
                end
                st.cdt = ts
            end
            st.dlgrp = group
            local r = st.cdr + st.cds * (now - st.cdt)
            local n = st.cdn
            if n == nil or r > n + 0.35 or r <= n - 1.35 then
                n = math.ceil(r - 0.001)
            end
            st.cdn = n
            if n < 1 then n = 1 end
            return n
        end
        -- Hitungan tampil: batas waktu absolut. Turun tepat 1 detik per detik; berubah hanya bila prediksi bergeser.
        -- group = sisi (panas / netral / dingin): hitungan tidak di-reset saat fase berganti dalam sisi yang sama.
        local function StoneCountdown(st, group, now)
            local eta = st.eta
            if eta == nil then
                st.dl = nil
                return nil
            end
            local target = st.etat + eta
            local dl = st.dl
            if dl == nil or st.dlgrp ~= group or now - (st.dlt or now) > 5 then
                dl = target
            else
                local dt = now - st.dlt
                if dt < 0 then dt = 0 end
                local diff = target - dl
                if math.abs(diff) > CFG.SNAP then
                    dl = target
                elseif diff > CFG.DEAD then
                    dl = dl + math.min(diff, (CFG.UP + 1) * dt)
                elseif diff < -CFG.DEAD then
                    dl = dl - math.min(-diff, CFG.DN * dt)
                end
            end
            st.dl, st.dlgrp, st.dlt = dl, group, now
            local secs = dl - now
            if secs < 1 then secs = 1 end
            return math.ceil(secs - 0.001)
        end

        ----------------------------------------------------------------
        -- Tampilan di tile
        ----------------------------------------------------------------
        -- Tugas tambahan 0.25 detik per tile stone supaya angka berubah tiap detik, bukan 2 detik sekali.
        local function StartFast(self)
            if self.cp_fast ~= nil or self.inst == nil then
                return
            end
            local ok, task = pcall(function()
                return self.inst:DoPeriodicTask(CFG.TICK, function()
                    Safe(self)
                end)
            end)
            if ok then
                self.cp_fast = task
            end
        end

        local function UpdateStone(self)
            local item = self.item
            self.cp_thstone = true
            if self.dragging then
                HideAll(self)
                return
            end

            local aL, aR = StoneAmb(item)
            local exact = StoneExact(item)
            local level = StoneLevel(self, item)
            if level == nil and exact ~= nil and aL ~= nil then
                level = StoneLevelOfTemp(exact, aL)
            end
            if level == nil then
                HideAll(self)
                StartTask(self)
                return
            end

            local now = GetTime()
            local left, st, env, secs
            if aL ~= nil then
                local D
                env = StoneEnv(self, item)
                D, st = StoneTrack(item, level, aL, aR, env)
                if timemode and exact == nil then
                    if st.etat == nil or st.elv ~= level or now - st.etat >= 1 then
                        st.eta = StoneTarget(item, st, level, aL, aR, env)
                        st.etat, st.elv = now, level
                    end
                    secs = StoneCountdown2(st, (level >= 4 and 4) or (level <= 2 and 2) or 3, now)
                    if secs ~= nil then
                        left = Clock(secs)
                    elseif level == 3 then
                        left = CFG.IDLE
                    end
                end
                if left == nil then
                    -- angka derajat polos di semua fase (tanpa "~"); "~" hanya muncul lewat CFG.IDLE di mode Time
                    left = (exact ~= nil) and (Rnd(exact) .. DEG) or (Rnd(D) .. DEG)
                end
            elseif exact ~= nil then
                left = Rnd(exact) .. DEG
            else
                HideAll(self)
                StartTask(self)
                return
            end

            -- Denyut bingkai (hanya gaya Frame), hanya saat stone didorong ke arah warna fasenya:
            --   warm / hot      : hanya saat dipanaskan sumber panas (Teq di atas suhu stone)
            --   freeze / cold   : hanya saat didinginkan sumber dingin atau lemari es (Teq di bawah suhu stone)
            --   netral          : tidak ada bingkai, tidak berdenyut
            local pulse = false
            if st ~= nil and env ~= nil and st.Teq ~= nil and st.U ~= nil then
                if level >= 4 then
                    pulse = env.nexo > 0 and st.Teq > st.U + 0.5
                elseif level <= 2 then
                    pulse = (env.nendo > 0 or env.fridge) and st.Teq < st.U - 0.5
                end
            end

            Paint(self, level, nil, true)
            SetPulse(self, slotstyle == 2 and pulse)
            local tcol = (slotstyle == 1 and level ~= 3) and COLORS[level] or "white"
            if slotstyle == 1 and level == 3 and secs ~= nil and st ~= nil and aL ~= nil then
                -- hanya gaya 1 (teks berwarna); gaya Frame (2) dan Background (3) tetap putih
                local c = nil
                if env ~= nil and env.fridge then
                    c = NCOL.cold
                elseif st.Teq ~= nil and st.Teq > aL + STONE_REL[3] then
                    c = NCOL.warm
                elseif st.Teq ~= nil and st.Teq < aL + STONE_REL[2] then
                    c = NCOL.cold
                end
                if c ~= nil then
                    item.cp_ncol = c
                else
                    -- arah sudah lewat tapi angka masih tampil: pakai warna terakhir, jangan putih
                    c = item.cp_ncol or ((st.Teq ~= nil and st.Teq < aL) and NCOL.cold or NCOL.warm)
                end
                tcol = c
            else
                item.cp_ncol = nil
            end
            SetText(self, left, tcol)
            StartTask(self)
            StartFast(self)
            if CFG.DEBUG and st ~= nil and (item.cp_trt == nil or now - item.cp_trt >= 1) then   -- PELACAK sementara, 1x per detik
                item.cp_trt = now
                local ex = ""
                if env ~= nil and env.exo ~= nil then
                    for i = 1, math.min(env.nexo or 0, 3) do
                        ex = ex .. string.format("%.1f", env.exo[i]) .. ","
                    end
                end
                Log("TRACE tampil=" .. tostring(left)
                    .. " lv=" .. tostring(level)
                    .. " aL=" .. (aL ~= nil and string.format("%.2f", aL) or "-")
                    .. " aR=" .. (aR ~= nil and string.format("%.2f", aR) or "-")
                    .. " T=" .. (st.T ~= nil and string.format("%.2f", st.T) or "-")
                    .. " Teq=" .. (st.Teq ~= nil and string.format("%.1f", st.Teq) or "-")
                    .. " tgt=" .. ((st.eta ~= nil and st.etat ~= nil) and string.format("%.1f", st.etat + st.eta - now) or "-")
                    .. " r=" .. (st.cdr ~= nil and string.format("%.1f", st.cdr + st.cds * (now - st.cdt)) or "-")
                    .. " s=" .. (st.cds ~= nil and string.format("%.2f", st.cds) or "-")
                    .. " exo=" .. ex)
            end
            if CFG.DEBUG and item.cp_lvlog ~= level then   -- dicatat per stone saat fase berganti
                item.cp_lvlog = level
                Log("id=" .. tostring(item.GUID) .. " level=" .. level .. " fase=" .. tostring(aL and string.format("%.1f", aL))
                    .. " T=" .. (st ~= nil and string.format("%.1f", st.T) or "-")
                    .. " Teq=" .. (st ~= nil and st.Teq ~= nil and string.format("%.1f", st.Teq) or "-")
                    .. " tampil=" .. left
                    .. " eta=" .. ((st ~= nil and st.eta ~= nil) and (string.format("%.0f", st.eta) .. "s") or "-")
                    .. " skala=" .. string.format("%.2f", scale.up))
            end
        end

        return UpdateStone
    end)()
    Safe = function(self)
        local ok, err = pcall(function()
            local item = self.item
            if item == nil or not item:IsValid() then
                return
            end
            if Kind(item) == "tool" then
                UpdateTool(self)
            elseif Kind(item) == "stone" then
                UpdateStone(self)
            end
        end)
        if not ok and not errlogged then
            errlogged = true
            print("[Item Status Display] suhu error: " .. tostring(err))
        end
    end

    -- Angka durability: warna dan font tetap dari mode Points (mengikuti Colour Settings); hanya skala dan posisi mengikuti
    -- pengaturan thermal. Pojok kanan bawah; bila teks suhu dipilih "bawah" pindah ke pojok kanan atas.
    local function StylePoints(self)
        local t = self.percent
        if t == nil or not t.shown then
            return
        end
        local s = DIG_SCALE[textsize]
        if displaymode == 1 then
            s = s * 0.9   -- mode Persen: teks "100%" lebih kecil dari angka points (naikkan/turunkan sesuai selera)
            local str = t:GetString()
            if str ~= nil and #str >= 4 then
                s = s * 0.92   -- "100%" (4 karakter) sedikit lebih kecil dari "75%"
            end
        end
        t:SetScale(s, s, 1)
        local w, h = Size(t)
        w = (w or 24) * s
        h = (h or 36) * s
        local sw, sh = SlotSize(self)
        local y
        if textpos == 1 then
            y = sh / 2 - DIG_PAD - h / 2
        else
            y = -sh / 2 + DIG_PAD + h / 2
        end
        t:SetPosition(sw / 2 - DIG_PAD - w / 2, y, 0)
    end

    -- Hook ------------------------------------------------------------------
    local _UpdateTemp = ItemTile.UpdateTemperaturePercent
    function ItemTile:UpdateTemperaturePercent(temperature, mintemp, maxtemp)
        _UpdateTemp(self, temperature, mintemp, maxtemp)
        Safe(self)
    end

    local _Refresh = ItemTile.Refresh
    function ItemTile:Refresh(...)
        _Refresh(self, ...)
        Safe(self)
    end

    -- Thermic tools selalu tampil sebagai angka durability di semua mode: tanpa persen, bar, dan widget equip.
    -- Pengaturan mode dipaksa hanya selama pemanggilan SetPercent milik tools, lalu dikembalikan.
    if ItemTile.SetPercent ~= nil then
        local _SetPercent2 = ItemTile.SetPercent
        function ItemTile:SetPercent(percent, ...)
            local it = self.item
            if it ~= nil and Kind(it) == "tool" then
                if DEBUG and type(percent) == "number" then
                    -- patah menghabiskan 1 pemakaian (finiteuses:Use(1)): angka durability turun tepat saat SERVER mematahkan tool
                    local st = it.cp_th
                    if st == nil then
                        st = {}
                        it.cp_th = st
                    end
                    if st.pct ~= nil and percent < st.pct - 0.001 then
                        Dbg("durability turun", 20, tostring(it.prefab) .. " " .. string.format("%.2f", st.pct) .. " -> "
                            .. string.format("%.2f", percent) .. " suhu=" .. tostring(ToolTemp(it)) .. " tag-patah=" .. tostring(it:HasTag("broken")))
                    end
                    st.pct = percent
                end
                local dm, pp, ws, hf = displaymode, pointsposition, WDC.show, WDC.hidefull
                displaymode, pointsposition, WDC.show, WDC.hidefull = (dm == 1) and 1 or 4, 1, 0, 0
                local ok, err = pcall(_SetPercent2, self, percent, ...)
                displaymode, pointsposition, WDC.show, WDC.hidefull = dm, pp, ws, hf
                if not ok and not WDC.thtoolerrlogged then
                    WDC.thtoolerrlogged = true
                    print("[Item Status Display] suhu: SetPercent tools error: " .. tostring(err))
                end
                local ok2, err2 = pcall(StylePoints, self)
                if not ok2 and not errlogged then
                    errlogged = true
                    print("[Item Status Display] suhu error (angka durability): " .. tostring(err2))
                end
                Safe(self)
                return
            end
            if it ~= nil and Kind(it) == "stone" then
                -- Stone sama seperti tools: durability selalu tampil sebagai angka di semua mode (tanpa persen, bar,
                -- dan widget equip). Warna angka tetap mengikuti Colour Settings. Pengaturan mode dipaksa hanya
                -- selama pemanggilan SetPercent milik stone, lalu dikembalikan.
                local dm, pp, ws, hf = displaymode, pointsposition, WDC.show, WDC.hidefull
                displaymode, pointsposition, WDC.show, WDC.hidefull = (dm == 1) and 1 or 4, 1, 0, 0
                local ok, err = pcall(_SetPercent2, self, percent, ...)
                displaymode, pointsposition, WDC.show, WDC.hidefull = dm, pp, ws, hf
                if not ok and not WDC.thstoneerrlogged then
                    WDC.thstoneerrlogged = true
                    print("[Item Status Display] suhu: SetPercent stone error: " .. tostring(err))
                end
                pcall(StylePoints, self)
                Safe(self)
                return
            end
            return _SetPercent2(self, percent, ...)
        end
    end

    -- Meter bawaan (latar merah patah / meter hijau) tidak boleh menyala lagi setelah ShowSpoilage.
    if ItemTile.ShowSpoilage ~= nil then
        local _ShowSpoilage2 = ItemTile.ShowSpoilage
        function ItemTile:ShowSpoilage(...)
            _ShowSpoilage2(self, ...)
            if self.cp_thtool then
                HideVanilla(self)
            end
        end
    end

    -- Saat di-drag, latar dan teks ikut disembunyikan (dipulihkan oleh pembacaan ulang berkala).
    if ItemTile.StartDrag ~= nil then
        local _StartDrag2 = ItemTile.StartDrag
        function ItemTile:StartDrag(...)
            _StartDrag2(self, ...)
            if self.cp_thtool or self.cp_thstone then
                HideAll(self)
            end
        end
    end

    -- Tile baru: cek sekali setelah dibuat, jaga-jaga Refresh belum terpanggil (penting buat thermal stone).
    if WDC.postconstruct ~= nil then
        WDC.postconstruct("widgets/itemtile", function(self)
            if self.inst ~= nil then
                self.inst:DoTaskInTime(0, function() Safe(self) end)
            end
        end)
    end
end)
if not okth then
    print("[Item Status Display] modul suhu gagal dimuat: " .. tostring(errth))
end
-- ===== Kelembapan desiccant (desiccant pouch dan desiccant sack) ===============================================
-- Pengaturan di menu mod: Desiccant Moisture (DesiccantDisplay) dan Desiccant Text (DesiccantText).
-- Isi biru naik dari bawah slot mengikuti kelembapan item (0-100%, TUNING.MAX_WETNESS = 100), dengan garis permukaan
-- di depan ikon. Data: item.replica.inventoryitem:GetMoisturePercent(). Hanya tile desiccant yang disentuh.
local okmo, errmo = pcall(function()
    if ItemTile == nil or ItemTile.Refresh == nil then
        return
    end

    local show = GMCD("DesiccantDisplay")      -- 0 = Off, 1 = With Text (bawaan), 2 = Background Only
    if show ~= 0 and show ~= 2 then
        show = 1
    end
    if show == 0 then
        return
    end
    local icon_opt = GMCD("DesiccantIconPos")      -- 0 = Off, 1 = Top Right (bawaan), 2 = Top Left
    if icon_opt ~= 0 and icon_opt ~= 2 then
        icon_opt = 1
    end
    local icon_on = (icon_opt ~= 0)
    local icon_left = (icon_opt == 2)              -- true = pojok kiri atas
    local textmode = GMCD("DesiccantText")     -- 1 = Percent, 2 = Time (bawaan)
    if textmode ~= 1 then
        textmode = 2
    end
    local okt, Text = pcall(require, "widgets/text")
    local wanttext = (show == 1) and okt and Text ~= nil

    local MAXW = (type(TUNING.MAX_WETNESS) == "number" and TUNING.MAX_WETNESS > 0) and TUNING.MAX_WETNESS or 100
    local MOIST = { desiccant = true, desiccantboosted = true }
    local UPKEY = { desiccant = "DESICCANT_DRY_RATE", desiccantboosted = "DESICCANTBOOSTED_DRY_RATE" }
    local UPDEF = { desiccant = 0.5, desiccantboosted = 0.75 }
    local FILL = { 0.20, 0.55, 1.00, 0.44 }    -- isi: biru, alpha 0.48
    local EDGE = { 0.60, 0.85, 1.00, 0.70 }    -- garis permukaan air
    local EDGE_H = 1
    local FULL_ALPHA = 0.30                    -- alpha isi saat penuh (di atas bingkai wetness dan ikon)
    local FULL_KEY = 199                       -- 99,5% ke atas dianggap penuh
    local MAX_SHOW_SEC = 5999                  -- perkiraan waktu lebih dari ini tidak ditampilkan
    local POLL = 0.5
    local logged = {}

    local function Pct(item)
        local rep = item ~= nil and item.replica ~= nil and item.replica.inventoryitem or nil
        if rep == nil or rep.GetMoisturePercent == nil then
            return nil
        end
        local ok, v = pcall(rep.GetMoisturePercent, rep)
        if ok and type(v) == "number" and v == v then
            return math.max(0, math.min(1, v))
        end
        return nil
    end

    -- Laju serap saat desiccant menyerap air (unit per detik), dari TUNING.
    local function UpRate(prefab)
        local v = TUNING[UPKEY[prefab]]
        if type(v) == "number" and v > 0 then
            return v
        end
        return UPDEF[prefab] or 0.5
    end

    local function Ensure(self)
        if self.cp_mo ~= nil then
            return self.cp_mo
        end
        local w, h = 64, 64
        if self.image ~= nil and self.image.GetSize ~= nil then
            local ok, pw, ph = pcall(self.image.GetSize, self.image)
            if ok and type(pw) == "number" and pw > 0 and type(ph) == "number" and ph > 0 then
                w, h = pw, ph
            end
        end
        local ok1, fill = pcall(Image, "images/cp_bar.xml", "white.tex")
        local ok2, edge = pcall(Image, "images/cp_bar.xml", "white.tex")
        if not (ok1 and ok2 and fill ~= nil and edge ~= nil) then
            self.cp_mo = false
            print("[Item Status Display] gambar kelembapan gagal dimuat, fitur dimatikan untuk tile ini.")
            return false
        end
        fill = self:AddChild(fill)
        fill:SetClickable(false)
        fill:MoveToBack()
        fill:Hide()
        edge = self:AddChild(edge)
        edge:SetClickable(false)
        edge:Hide()

        local txt = nil
        if wanttext then
            local okx, t = pcall(function()
                local size = SPOIL_TXT_SIZE or 27
                local rh = size + 4
                local tx = self:AddChild(Text(NUMBERFONT, size))
                tx:SetClickable(false)
                tx:SetRegionSize(w, rh)
                if textmode == 2 then
                    tx:SetHAlign(ANCHOR_MIDDLE)
                    tx:SetPosition(size * 0.09, -h / 2 - 2 + rh / 2, 0)   -- Time: tengah bawah (0.09 = koreksi font yang agak ke kiri; naikkan bila masih ke kiri)
                else
                    tx:SetHAlign(ANCHOR_RIGHT)
                    tx:SetPosition(-3, -h / 2 - 2 + rh / 2, 0)    -- Percent: pojok kanan bawah, sama seperti teks spoilage
                end
                tx:SetColour(1, 1, 1, 1)
                tx:Hide()
                return tx
            end)
            if okx then
                txt = t
            end
        end

        self.cp_mo = { fill = fill, edge = edge, txt = txt, w = w, h = h, key = -1 }
        if self.cp_w == nil then
            self.cp_w, self.cp_h = w, h               -- ukuran tile untuk posisi ikon panah
        end
        return self.cp_mo
    end

    local function SetText(m, str)
        if m.txt == nil then
            return
        end
        if str == nil then
            if m.txtshown then
                m.txtshown = false
                m.txtstr = nil
                m.txt:Hide()
            end
            return
        end
        if m.txtstr ~= str then
            m.txtstr = str
            m.txt:SetString(str)
        end
        if not m.txtshown then
            m.txtshown = true
            m.txt:Show()
        end
    end

    -- Jam digital: 200 dtk -> "3:20", 110 -> "1:50", 65 -> "1:05"
    -- Di bawah 1 menit: "59s", "58s", ... "5s", "1s"
    local function FormatDigital(sec)
        sec = math.floor(sec + 0.5)
        if sec < 0 then
            sec = 0
        end
        if sec < 60 then
            return sec .. "s"
        end
        return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
    end
    -- Teks: tidak ada saat kering atau penuh. Percent = persen air. Time = waktu sampai penuh saat menyerap,
    -- atau perkiraan waktu sampai kering saat mengering (laju kering diukur dari perubahan kelembapan).
    local function TextFor(m, item, pct, units)
        if m.key <= 0 or m.key >= FULL_KEY then
            return nil
        end
        if textmode == 1 then
            return math.floor(pct * 100 + 0.5) .. "%"
        end
        local rate = m.rate
        if rate == nil or rate == 0 then
            return nil
        end
        local sec
        if rate > 0 then
            sec = (MAXW - units) / UpRate(item.prefab)
        else
            sec = units / (-rate)
        end
        if sec > MAX_SHOW_SEC then
            return nil
        end
        return FormatDigital(sec)
    end

    local function Paint(self)
        local m = Ensure(self)
        if not m then
            return nil
        end
        if self.dragging or self.cp_modrag then
            m.fill:Hide()
            m.edge:Hide()
            SetText(m, nil)
            return nil
        end
        local item = self.item
        local pct = Pct(item)
        if pct == nil then
            if not logged.nodata then
                logged.nodata = true
                WDC.ilog("[Item Status Display] kelembapan " .. tostring(item ~= nil and item.prefab) .. ": tidak ada data kelembapan")
            end
            SetText(m, nil)
            return nil
        end
        if not logged[item.prefab] then
            logged[item.prefab] = true
            WDC.ilog("[Item Status Display] kelembapan " .. tostring(item.prefab) .. ": terbaca " .. string.format("%.1f", pct * 100) .. "%")
        end

        -- Laju perubahan (unit per detik), diukur tiap 2 detik atau lebih. Disimpan di item (bukan di tile) supaya
        -- tidak hilang saat item dipindah slot atau tile dibuat ulang (mis. setelah pause).
        local units = pct * MAXW
        local now = GetTime()
        local s = item.cp_dm
        if s == nil then
            s = {}
            item.cp_dm = s
        end
        if s.t == nil or now - s.t > 30 then
            s.t, s.u, s.rate = now, units, nil
        elseif now - s.t >= 2 then
            local r = (units - s.u) / (now - s.t)
            if math.abs(r) < 0.01 then
                s.rate = 0
            elseif s.rate ~= nil and s.rate ~= 0 then
                s.rate = s.rate * 0.5 + r * 0.5
            else
                s.rate = r
            end
            s.t, s.u = now, units
        end
        m.rate = s.rate

        local key = math.floor(pct * 200 + 0.5)    -- langkah 0,5%, isi digambar ulang hanya bila berubah
        if m.key ~= key then
            m.key = key
            if key <= 0 then
                m.fill:Hide()
                m.edge:Hide()
            else
                -- Penuh: isi dipindah ke depan, di atas bingkai biru wetness bawaan game. Selain itu di belakang ikon.
                local full = key >= FULL_KEY
                if m.full ~= full then
                    m.full = full
                    if full then
                        m.fill:MoveToFront()
                        m.edge:MoveToFront()
                    else
                        m.fill:MoveToBack()
                    end
                end
                local hf = math.max(EDGE_H, m.h * pct)
                m.fill:SetSize(m.w, hf)
                m.fill:SetPosition(0, (hf - m.h) / 2, 0)
                m.fill:SetTint(FILL[1], FILL[2], FILL[3], full and FULL_ALPHA or FILL[4])
                m.fill:Show()
                m.edge:SetSize(m.w, EDGE_H)
                m.edge:SetPosition(0, -m.h / 2 + hf - EDGE_H / 2, 0)
                m.edge:SetTint(EDGE[1], EDGE[2], EDGE[3], EDGE[4])
                m.edge:Show()
            end
        end

        if self.dragging or self.cp_modrag then
            SetText(m, nil)
        else
            SetText(m, TextFor(m, item, pct, units))
        end
        -- Panah turun saat desiccant sedang mengering (kelembapan turun), bagian dari ikon status
        if icon_on and WDC.icon_set ~= nil then
            local kind = nil
            if not (self.dragging or self.cp_modrag) and m.rate ~= nil and m.rate < 0 and m.key > 0 then
                kind = "down"
            end
            self.cp_icoleft = icon_left   -- posisi ikon desiccant diatur sendiri (menu Desiccant Info)
            WDC.icon_set(self, kind, true)
        end
        return pct
    end

    local function Hook(self)
        local it = self.item
        if self.cp_mohooked or it == nil or MOIST[it.prefab] ~= true or self.inst == nil then
            return
        end
        self.cp_mohooked = true
        local function on()
            pcall(Paint, self)
        end
        self.inst:ListenForEvent("desiccant.playsfx", on, it)
        self.inst:ListenForEvent("isdampdirty", on, it)
        self.inst:ListenForEvent("wetnesschange", on, it)
        self.inst:DoPeriodicTask(POLL, on)
        on()
    end
    -- Item di-drag atau di-hold: teks disembunyikan. Tile hasil drag dibuang saat item dilepas, dan tile di slot
    -- baru langsung menampilkan teks lagi (laju disimpan di item, jadi tidak perlu diukur ulang).
    if ItemTile.StartDrag ~= nil then
        local _StartDragMo = ItemTile.StartDrag
        function ItemTile:StartDrag(...)
            _StartDragMo(self, ...)
            self.cp_modrag = true
            if WDC.icon_set ~= nil then
                WDC.icon_set(self, nil)
            end
            local m = self.cp_mo
            if m then
                m.fill:Hide()
                m.edge:Hide()
                SetText(m, nil)
            end
        end
    end
    local _RefreshMo = ItemTile.Refresh
    function ItemTile:Refresh(...)
        _RefreshMo(self, ...)
        pcall(Hook, self)
    end

    if WDC.postconstruct ~= nil then
        WDC.postconstruct("widgets/itemtile", function(self)
            if self.inst ~= nil then
                self.inst:DoTaskInTime(0, function() pcall(Hook, self) end)
            end
        end)
    end
end)
if not okmo then
    print("[Item Status Display] modul kelembapan gagal dimuat: " .. tostring(errmo))
end

-- ===== BINGKAI PERINGATAN BASAH (TAHAP 2: RISING FRAME DAN CORNER CLOCKWISE) ===================================
-- Saat hujan, item yang mulai basah mendapat bingkai biru muda yang digambar pelan-pelan:
--   Rising Frame     : mulai dari tengah bawah, tumbuh ke kiri dan kanan, naik di kedua sisi, lalu menutup di tengah atas.
--   Corner Clockwise : mulai dari sudut kiri atas, mengelilingi slot searah jarum jam (atas -> kanan -> bawah -> kiri).
-- Tebalnya sama dengan bingkai basah bawaan game, warnanya sedikit lebih muda. Saat bingkai penuh, item jadi basah
-- dan bingkai bawaan game yang tampil. Saat item mengering, bingkai muncul lagi dan ditarik mundur sampai hilang.
-- Bingkai duduk di posisi yang sama dengan bingkai basah bawaan dan berada DI BAWAH ikon, bingkai spoilage, dan
-- bingkai thermal, jadi bingkai-bingkai itu tetap terlihat jelas di atasnya.
-- Saat item yang sudah basah mulai mengering (kelembapan turun), bingkai peringatan langsung muncul penuh DI ATAS
-- bingkai biru bawaan lalu menyusut mengikuti kelembapan, tanpa menunggu bingkai bawaan hilang.
-- Angka acuan (diverifikasi dari script game): batas basah = TUNING.MOISTURE_WET_THRESHOLD (35), batas kering =
-- TUNING.MOISTURE_DRY_THRESHOLD (15), kelembapan maksimum = TUNING.MAX_WETNESS (100). Item hanya bisa selembap
-- "target"-nya (kelembapan pemilik, atau kelembapan tanah bila di tanah), naik 0,5 per detik dan turun 1 per detik.
-- Pilihan lewat menu mod: Desiccant Info > Wetness Warning Frame (Rising Frame / Corner Clockwise / Off).
do
    local ok_wl, err_wl = pcall(function()
        local okc, cfg = pcall(GMCD, "WetFrame")
        if okc and cfg == 0 then
            return
        end
        local WL_MODE = (okc and cfg == 2) and 2 or 1    -- 1 = Rising Frame, 2 = Corner Clockwise

        -- Batas basah dibaca dari TUNING game (bawaan 35 dari 100 = 0,35), bukan angka tetap.
        local MAXW = (type(TUNING.MAX_WETNESS) == "number" and TUNING.MAX_WETNESS > 0) and TUNING.MAX_WETNESS or 100
        local WETT = (type(TUNING.MOISTURE_WET_THRESHOLD) == "number" and TUNING.MOISTURE_WET_THRESHOLD > 0)
            and TUNING.MOISTURE_WET_THRESHOLD or 35
        local WL_AT = math.max(0.01, math.min(1, WETT / MAXW))
        local WL_THICK = 5.5                            -- tebal bingkai (sama dengan bingkai basah bawaan)
        local WL_OUT = 1                                -- menjorok keluar 1 unit dari tepi ikon, sama seperti bingkai basah bawaan
        local WL_COLOUR = { 0.38, 0.58, 0.85, 1.0 }     -- biru sedikit lebih muda dari bingkai basah bawaan (0.19, 0.38, 0.66)
        local WL_STEPS = 90                             -- jumlah langkah gambar (makin kecil makin hemat)
        local WL_MIN = 0.003                            -- di bawah 0,3% belum ada bingkai
        local WL_EPS = 0.00002                          -- perubahan kelembapan terkecil yang dianggap naik atau turun
        local WL_DRYWIN = 3                             -- detik: dianggap sedang mengering bila ada penurunan dalam rentang ini
        -- Item tertentu hanya berstatus basah saat kelembapannya PENUH (100), bukan 35 (SetOnlyWetWhenSaturated di game).
        -- Client tidak bisa tahu itu sebelumnya, jadi dipelajari: bila sebuah item baru jadi basah tepat di 100%,
        -- jenis item itu (prefab) ditandai dan batas basahnya dianggap 100 untuk seterusnya (selama game berjalan).
        local WL_SAT = {}

        if ItemTile == nil or ItemTile.Refresh == nil or WDC.postconstruct == nil then
            return
        end
        local NOWL = { desiccant = true, desiccantboosted = true }   -- desiccant punya tampilan air sendiri

        local function Cl(v, lo, hi)
            if v < lo then
                return lo
            elseif v > hi then
                return hi
            end
            return v
        end

        local function MakeLine(parent)
            local ok, img = pcall(Image, "images/cp_bar.xml", "white.tex")
            if not ok or img == nil then
                return nil
            end
            img = parent:AddChild(img)
            img:SetClickable(false)
            img:SetTint(WL_COLOUR[1], WL_COLOUR[2], WL_COLOUR[3], WL_COLOUR[4])
            img:MoveToBack()        -- di belakang ikon dan bingkai lain, sama seperti bingkai basah bawaan
            img:Hide()
            return img
        end

        local wl_logged = false

        -- Dibuat sekali per tile (Rising Frame 6 gambar, Corner Clockwise 4 gambar), hanya saat item mulai basah (hemat RAM).
        local function Ensure(self)
            if self.cp_wl ~= nil then
                return self.cp_wl
            end
            local w, h = 64, 64
            if self.image ~= nil and self.image.GetSize ~= nil then
                local ok, pw, ph = pcall(self.image.GetSize, self.image)
                if ok and type(pw) == "number" and pw > 0 and type(ph) == "number" and ph > 0 then
                    w, h = pw, ph
                end
            end
            local parts = {}
            for i = 1, (WL_MODE == 2 and 4 or 6) do
                local img = MakeLine(self)
                if img == nil then
                    for j = 1, #parts do
                        parts[j]:Kill()
                    end
                    self.cp_wl = false
                    print("[Item Status Display] gambar bingkai basah gagal dimuat, fitur dimatikan untuk tile ini.")
                    return false
                end
                parts[i] = img
            end
            local function SendBack(wd)
                if wd ~= nil and wd.MoveToBack ~= nil then
                    wd:MoveToBack()
                end
            end
            -- Urutan asli di game (belakang ke depan): bg, spoilage, highlight_root, wetness, ... lalu ikon. Dikirim ke
            -- belakang dari yang paling depan ke yang paling belakang supaya urutan aslinya tetap terjaga, dan
            -- bingkai peringatan berada tepat di depan bingkai basah bawaan.
            SendBack(self.wetness)
            SendBack(self.highlight_root)
            SendBack(self.spoilage)
            SendBack(self.bg)
            SendBack(self.cp_back)
            if type(self.cp_thshades) == "table" then
                for _, sh in ipairs(self.cp_thshades) do
                    SendBack(sh)
                end
            end
            SendBack(self.cp_thfill)
            SendBack(self.cp_thbase)
            if not wl_logged then
                wl_logged = true
                WDC.ilog("[Item Status Display] bingkai basah bawaan (self.wetness) ditemukan: " ..
                    ((self.wetness ~= nil and self.wetness.MoveToBack ~= nil) and "ya" or "tidak"))
            end
            local T = WL_THICK + WL_OUT
            w, h = w + 2 * WL_OUT, h + 2 * WL_OUT
            self.cp_wl = { parts = parts, W = w, H = h, T = T, b = math.max(1, h - 2 * T), key = -1 }
            return self.cp_wl
        end

        local function Put(img, w, h, x, y)
            if w < 0.5 or h < 0.5 then
                img:Hide()
            else
                img:SetSize(w, h)
                img:SetPosition(x, y, 0)
                img:Show()
            end
        end

        -- Corner Clockwise: kepala garis mulai dari sudut kiri atas -> sepanjang atas ke kanan -> sisi kanan turun ->
        -- sepanjang bawah ke kiri -> sisi kiri naik, berhenti tepat di bawah sudut kiri atas. Sudut atas ikut garis atas,
        -- sudut bawah ikut garis bawah.
        local function DrawLoop(m, key)
            local P = m.parts
            if key <= 0 then
                for i = 1, 4 do
                    P[i]:Hide()
                end
                return
            end
            local W, H, T, b = m.W, m.H, m.T, m.b
            local s = math.min(1, key / WL_STEPS) * (2 * W + 2 * b)
            local l1 = Cl(s, 0, W)
            local l2 = Cl(s - W, 0, b)
            local l3 = Cl(s - W - b, 0, W)
            local l4 = Cl(s - 2 * W - b, 0, b)
            Put(P[1], l1, T, -W / 2 + l1 / 2, H / 2 - T / 2)             -- atas, kiri ke kanan
            Put(P[2], T, l2, W / 2 - T / 2, H / 2 - T - l2 / 2)          -- sisi kanan, turun
            Put(P[3], l3, T, W / 2 - l3 / 2, -H / 2 + T / 2)             -- bawah, kanan ke kiri
            Put(P[4], T, l4, -W / 2 + T / 2, -H / 2 + T + l4 / 2)        -- sisi kiri, naik
        end

        -- Rising Frame: kedua ujung mulai dari tengah garis bawah, satu ke kanan dan satu ke kiri (sudut bawah ikut
        -- garis bawah), lalu naik di sisi masing-masing, lalu garis atas menutup dari kedua sudut menuju tengah
        -- (sudut atas ikut garis atas). Saat penuh, kedua ujung bertemu di tengah atas.
        local function DrawRise(m, key)
            local P = m.parts
            if key <= 0 then
                for i = 1, 6 do
                    P[i]:Hide()
                end
                return
            end
            local W, H, T, b = m.W, m.H, m.T, m.b
            local a = W / 2
            local s = math.min(1, key / WL_STEPS) * (W + b)
            local l1 = Cl(s, 0, a)
            local l2 = Cl(s - a, 0, b)
            local l3 = Cl(s - a - b, 0, a)
            Put(P[1], l1, T, l1 / 2, -H / 2 + T / 2)                     -- bawah, tengah ke kanan
            Put(P[2], T, l2, W / 2 - T / 2, -H / 2 + T + l2 / 2)         -- sisi kanan, naik
            Put(P[3], l3, T, W / 2 - l3 / 2, H / 2 - T / 2)              -- atas, kanan ke tengah
            Put(P[4], l1, T, -l1 / 2, -H / 2 + T / 2)                    -- bawah, tengah ke kiri
            Put(P[5], T, l2, -W / 2 + T / 2, -H / 2 + T + l2 / 2)        -- sisi kiri, naik
            Put(P[6], l3, T, -W / 2 + l3 / 2, H / 2 - T / 2)             -- atas, kiri ke tengah
        end

        local Draw = (WL_MODE == 2) and DrawLoop or DrawRise

        -- Mengembalikan true bila bingkai sedang tampil (poller memakai ini untuk tahu masih ada yang bergerak).
        --   Belum basah              : bingkai tumbuh mengikuti kelembapan (kelembapan / batas basah).
        --   Sudah basah, tidak turun : bingkai disembunyikan (bingkai biru bawaan yang tampil).
        --   Sudah basah, sedang turun: bingkai langsung tampil penuh di atas bingkai bawaan lalu menyusut.
        --   Sudah kering lagi        : bingkai terus menyusut sampai kelembapan 0.
        local function Paint(self)
            local item = self.item
            if item == nil or self.cp_wl == false then
                return false
            end
            local frac = 0
            local rep = item.replica ~= nil and item.replica.inventoryitem or nil
            -- tile item yang sedang dipegang kursor (isactivetile) atau diseret tidak menampilkan bingkai basah bawaan
            if rep ~= nil and rep.GetMoisturePercent ~= nil and not (self.isactivetile or self.dragging or self.cp_modrag) then
                local ok, v = pcall(rep.GetMoisturePercent, rep)
                if ok and type(v) == "number" and v == v then
                    local wet = false
                    if rep.IsWet ~= nil then
                        local ok2, w = pcall(rep.IsWet, rep)
                        wet = ok2 and w and true or false
                    end
                    local now = GetTime()
                    -- arah perubahan: ada penurunan dalam WL_DRYWIN detik terakhir = sedang mengering
                    local last = self.cp_wlv
                    if last ~= nil then
                        if v < last - WL_EPS then
                            self.cp_wlt = now
                        elseif v > last + WL_EPS then
                            self.cp_wlt = nil
                        end
                    end
                    self.cp_wlv = v
                    -- belajar: baru jadi basah tepat di kelembapan penuh = item "hanya basah saat jenuh"
                    if wet and self.cp_wlw == false and v >= 0.995 then
                        WL_SAT[item.prefab] = true
                    end
                    self.cp_wlw = wet
                    if v > WL_MIN then
                        local at = WL_SAT[item.prefab] and 1 or WL_AT
                        local drying = self.cp_wlt ~= nil and (now - self.cp_wlt) < WL_DRYWIN
                        -- tampil di atas bingkai bawaan hanya bila widget bingkai bawaan ada (kalau tidak ada, perilaku lama)
                        local vw = self.wetness
                        local over = vw ~= nil and vw.MoveToBack ~= nil
                        if (not wet) or (drying and over) then
                            frac = math.min(1, v / at)
                        end
                    end
                end
            end
            local key = math.floor(frac * WL_STEPS + 0.5)
            local m = self.cp_wl
            if m == nil then
                if key <= 0 then
                    return false
                end
                m = Ensure(self)
                if not m then
                    return false
                end
            end
            if m.key ~= key then
                m.key = key
                Draw(m, key)
            end
            return key > 0
        end

        -- Satu pengecek bersama untuk semua tile (bukan satu per tile), supaya ringan di HP.
        local reg = setmetatable({}, { __mode = "k" })
        local ticks, active = 0, true

        local function Hook(self)
            local it = self.item
            if self.cp_wlhooked or it == nil or NOWL[it.prefab] == true or self.inst == nil then
                return
            end
            self.cp_wlhooked = true
            reg[self] = true
            -- saat status basah/kering berubah, gambar ulang seketika (peristiwa yang sama dipakai tile bawaan game)
            self.inst:ListenForEvent("wetnesschange", function() pcall(Paint, self) end, it)
            pcall(Paint, self)
        end

        local _RefreshWl = ItemTile.Refresh
        function ItemTile:Refresh(...)
            _RefreshWl(self, ...)
            pcall(Hook, self)
        end

        WDC.postconstruct("widgets/itemtile", function(self)
            if self.inst ~= nil then
                self.inst:DoTaskInTime(0, function() pcall(Hook, self) end)
            end
        end)

        WDC.postconstruct("screens/playerhud", function(hud)
            hud.inst:DoPeriodicTask(0.5, function()
                local raining = TheWorld ~= nil and TheWorld.state ~= nil and TheWorld.state.israining
                ticks = ticks + 1
                -- tidak hujan dan tidak ada bingkai yang bergerak: cek santai tiap 2 detik saja
                if not raining and not active and ticks % 4 ~= 0 then
                    return
                end
                active = false
                for tile in pairs(reg) do
                    local inst = tile.inst
                    if inst == nil or not inst:IsValid() then
                        reg[tile] = nil
                    else
                        local ok, on = pcall(Paint, tile)
                        if ok and on then
                            active = true
                        end
                    end
                end
            end)
        end)
    end)
    if not ok_wl then
        print("[Item Status Display] bingkai basah gagal dimuat: " .. tostring(err_wl))
    end
end
-- ===== Pembaruan tile untuk persen persis dari server (hanya mode Points) ======================================
-- Client hanya diberi tahu saat persen 1% berubah. Variabel cp_exact berubah di setiap pemakaian, jadi tile digambar
-- ulang tiap kali nilainya berubah supaya angka turun satu per satu.
local okex, errex = pcall(function()
    if ItemTile == nil or ItemTile.Refresh == nil or displaymode ~= 4 then
        return
    end

    local function Hook(self)
        local item = self.item
        if self.cp_exhooked or item == nil or self.inst == nil then
            return
        end
        local rep = item.replica ~= nil and item.replica.inventoryitem or nil
        local c = rep ~= nil and rep.classified or nil
        if c == nil or c.cp_exact == nil then
            return
        end
        self.cp_exhooked = true
        self.inst:ListenForEvent("cpexactdirty", function()
            if self.dragging then
                return
            end
            local ok, pu = pcall(function() return c.percentused:value() end)
            if ok and type(pu) == "number" and pu ~= 255 then
                pcall(function() self:SetPercent(pu / 100) end)
            end
        end, c)
    end

    local _RefreshEx = ItemTile.Refresh
    function ItemTile:Refresh(...)
        _RefreshEx(self, ...)
        pcall(Hook, self)
    end

    if WDC.postconstruct ~= nil then
        WDC.postconstruct("widgets/itemtile", function(self)
            if self.inst ~= nil then
                self.inst:DoTaskInTime(0, function() pcall(Hook, self) end)
            end
        end)
    end
end)
if not okex then
    print("[Item Status Display] modul persen persis gagal dimuat: " .. tostring(errex))
end

-- ===== Timer cooldown dan perisai item =========================================================================
-- (a) Item recharge (pocket watch Wanda dll): data server recharge/rechargetime (0-180, 180 = siap). Efek
--     biru dan kilau digambar oleh game sendiri untuk item bertag rechargeable.
-- (b) Bone Armor (armorskeleton): cooldown-nya komponen server-only. Tiap perisai bereaksi, server memakai MED_FUEL
--     (45 dari total 720 = 6,25%), jadi persen durability turun jelas; penurunan itu dijadikan tanda proc lalu
--     hitung mundur ARMOR_SKELETON_COOLDOWN.
-- (c) Thulecite Crown (ruinshat): selama perisai aktif item bertag "forcefield"; tag itu dipantau dan hitung
--     mundur ARMOR_RUINSHAT_DURATION ditampilkan.
-- Untuk (b) dan (c): angka/bar durability disembunyikan selama timer (mode Bar: bar tetap, angka timer di tengah
-- ikon), meter biru/hijau yang menyusut dan kilau putih di akhir digambar dengan animasi recharge_meter bawaan game.
local okcd, errcd = pcall(function()
    if GMCD("CooldownText") == 0 or ItemTile == nil or ItemTile.Refresh == nil then
        return
    end
    local okt, Text = pcall(require, "widgets/text")
    if not okt or Text == nil then
        return
    end
    local oku, UIAnim = pcall(require, "widgets/uianim")
    if not oku then
        UIAnim = nil
    end

    local POLL = 0.1                                          -- 10x/detik supaya desimal halus; hanya jalan selama ada timer
    local POLL_FAST = 0.1                                     -- item dengan meter: lebih halus
    local MIN_SHOW = 0.1                                      -- teks disembunyikan di bawah ini
    local DEC_MAX = 10                                        -- cooldown sampai segini (detik) tampil desimal
    local CDSTYLE = GMCD("CooldownStyle") or 1                -- 1 = putih transparan, 2 = biru (warna asli game, default menu), 3 = oranye
    local CD_SIZES = { 35, 41, 45 }                           -- Small, Normal, Large
    local CD_TXT = CD_SIZES[GMCD("CooldownTextSize") or 2] or 34
    local CD_COLONS = { 34, 38, 42 }                          -- ukuran teks m:ss (di atas 1 menit): Small, Normal, Large
    local CD_COLON = CD_COLONS[GMCD("CooldownTextSize") or 2] or 34
    -- Koreksi tengah: NUMBERFONT menggambar glyph agak ke kiri dari titik tengahnya.
    -- Geser ke kanan sebanding ukuran font. Kalau masih condong kiri naikkan 0.07 (mis. 0.10),
    -- kalau jadi kekanan turunkan (mis. 0.05).
    local CD_XRATIO = 0.07
    local function CdX(sz)
        return math.floor(sz * CD_XRATIO + 0.5)
    end
    local CD_POS = GMCD("CooldownTextPos") or 1               -- 1 = tengah ikon, 2 = di bawah ikon (default menu), 3 = di atas ikon
    local MIN_END = 0.05                                      -- timer (b)/(c) dianggap selesai di bawah ini
    local SHIELD = { ruinshat = true }                        -- perisai dideteksi lewat tag forcefield
    local BONE = { armorskeleton = true }                     -- cooldown dari penurunan persen durability
    local ROSE = { roseglasseshat = true }                    -- cooldown di pemain (net bool roseglasses_cooldown)
    local INSP = { inspectacleshat = true }                   -- cooldown lewat signallevel == 1
    local HIDE = { ruinshat = true, armorskeleton = true }    -- durability disembunyikan selama timer + meter
    local BONUS = {}                                          -- tidak ada lagi meter hijau; semua memakai warna cooldown

    -- warna meter { r, g, b, alpha }; alpha lebih rendah dari bawaan (0.54 / 0.64) supaya tidak menyatu dengan slot biru
    local COLS
    if CDSTYLE == 2 then
        -- biru/hijau seperti bawaan game
        COLS = {
            cooldown = { frame = { 0, 0, 0.3, 0.30 }, rec = { 0, 0, 0.4, 0.36 } },
            bonus = { frame = { 0, 0.2, 0, 0.34 }, rec = { 0, 0.3, 0, 0.40 } },
        }
    elseif CDSTYLE == 3 then
        -- amber/emas: terang di slot biru (equip), tetap kelihatan di slot krem (hotbar)
        COLS = {
            cooldown = { frame = { 0.2, 0.1, 0, 0.30 }, rec = { 1, 0.72, 0.2, 0.50 } },
            bonus = { frame = { 0.2, 0.1, 0, 0.30 }, rec = { 1, 0.72, 0.2, 0.50 } },
        }
    else
        -- putih dengan dasar gelap tipis: sapuan putih tetap kelihatan di slot krem
        COLS = {
            cooldown = { frame = { 0, 0, 0, 0.28 }, rec = { 1, 1, 1, 0.50 } },
            bonus = { frame = { 0, 0, 0, 0.28 }, rec = { 1, 1, 1, 0.50 } },
        }
    end
    -- Format angka cooldown: >= 60 dtk jam digital (7:20), di atas 10,5 dtk "59s", 10,5 dtk ke bawah desimal tanpa "s" (10.5, 9.9, 8.9)
    local function FormatCd(rem)
        -- Di atas 1 hari (8 menit): tampil hari desimal (1.1d, 14.5d). Tepat 1 hari ke bawah: m:ss seperti biasa (8:00).
        local day = DaySeconds()
        if rem > day + 0.001 then
            local t = math.ceil(rem / day * 10 - 0.001)
            if t < 11 then
                t = 11
            end
            if t % 10 == 0 then
                return string.format("%dd", math.floor(t / 10))      -- hari bulat: 15d, bukan 15.0d
            end
            return string.format("%d.%dd", math.floor(t / 10), t % 10)
        end
        if rem <= 10.5 then
            local t = math.ceil(rem * 10 - 0.001)
            if t > 999 then
                t = 999
            elseif t < 1 then
                t = 1
            end
            return string.format("%d.%d", math.floor(t / 10), t % 10)
        end
        local s = math.ceil(rem)
        if s >= 60 then
            return string.format("%d:%02d", math.floor(s / 60), s % 60)
        end
        return string.format("%ds", s)
    end
    -- ===== Timer portal Wanda dan perisai Thulecite Crown: teks mengikuti objek di dunia (client-only, tanpa net var) =====
    local HUD_ON = true                                       -- otomatis aktif selama pengaturan cooldown timer aktif
    local CD_WORLD_SIZES = { 34, 44, 56 }                     -- Small, Normal, Large
    local CD_WORLD_SZ = CD_WORLD_SIZES[GMCD("CooldownWorldSize") or 2] or 44
    local CD_WORLD_Y = 45                                     -- piksel di bawah kaki karakter (timer perisai)
    local CD_PORTAL_Y = 60                                    -- piksel di bawah pusat portal (sedikit lebih turun)
    local PORTAL_DUR = 10                                     -- StartTimer("closeportal", 10) di pocketwatch_portal.lua
    local PORTAL_RANGE_SQ = 25 * 25                           -- portal ditampilkan bila pemain dalam jarak ini
    local okf, FollowText = pcall(require, "widgets/followtext")
    if not okf then
        FollowText = nil
    end
    local CD_PRISON_Y = -60                                   -- piksel DI ATAS kaki target (negatif = naik); naikkan/turunkan sesuai selera
    local HUD = { portals = {}, bridges = {}, prisons = {}, plist = {}, shieldend = nil, task = nil, owner = nil, portal = { dy = CD_PORTAL_Y }, bridge = { dy = CD_PORTAL_Y }, shield = { dy = CD_WORLD_Y }, prison = { { dy = CD_PRISON_Y }, { dy = CD_PRISON_Y }, { dy = CD_PRISON_Y } } }

    local function EnsureFollow(slot)
        if slot.w ~= nil and slot.w.inst:IsValid() then
            return slot.w
        end
        local player = ThePlayer
        if FollowText == nil or player == nil or player.HUD == nil then
            return nil
        end
        local ok, w = pcall(function()
            local fw = player.HUD:AddChild(FollowText(NUMBERFONT, CD_WORLD_SZ))
            fw:MoveToBack()
            fw:SetHUD(player.HUD.inst)
            fw:Hide()
            return fw
        end)
        if not ok or w == nil then
            return nil
        end
        slot.w, slot.shown, slot.str, slot.target = w, false, nil, nil
        return w
    end

    local HUD_WHITE = { 1, 1, 1, 1 }
    local function HudSet(slot, left, target, col, dy)
        if left == nil or target == nil then
            if slot.shown then
                slot.shown = false
                slot.str = nil
                if slot.w ~= nil and slot.w.inst:IsValid() then
                    slot.w:Hide()
                end
            end
            return
        end
        local w = EnsureFollow(slot)
        if w == nil then
            return
        end
        if slot.target ~= target then
            slot.target = target
            w:SetTarget(target)
        end
        local str = FormatCd(left)
        if str ~= slot.str then
            slot.str = str
            w.text:SetString(str)
        end
        col = col or HUD_WHITE
        if slot.col ~= col then
            slot.col = col
            w.text:SetColour(col[1], col[2], col[3], col[4])
        end
        local d = dy or slot.dy
        if not slot.shown or slot.cur ~= d then
            slot.cur = d
            w:SetScreenOffset(0, -d * TheFrontEnd:GetHUDScale())
        end
        if not slot.shown then
            slot.shown = true
            w:Show()
        end
    end


    local function HudTick()
        local now = GetTime()
        local player = ThePlayer
        local pleft, pinst = nil, nil
        for inst, endt in pairs(HUD.portals) do
            local l = endt - now
            if l <= 0 or not inst:IsValid() then
                HUD.portals[inst] = nil
            elseif player ~= nil and player:GetDistanceSqToInst(inst) <= PORTAL_RANGE_SQ and (pleft == nil or l > pleft) then
                pleft, pinst = l, inst
            end
        end
        local bleft, binst, bdist = nil, nil, nil
        for inst, endt in pairs(HUD.bridges) do
            local l = endt - now
            if l <= 0 or not inst:IsValid() then
                HUD.bridges[inst] = nil
            elseif player ~= nil then
                local dsq = player:GetDistanceSqToInst(inst)
                if dsq <= PORTAL_RANGE_SQ and (bdist == nil or dsq < bdist) then
                    bleft, binst, bdist = l, inst, dsq        -- petak jembatan terdekat
                end
            end
        end
        local sleft = nil
        if HUD.shieldend ~= nil then
            local l = HUD.shieldend - now
            if l > 0 then
                sleft = l
            else
                HUD.shieldend = nil
            end
        end
        HudSet(HUD.portal, pleft, pinst)
        HudSet(HUD.bridge, bleft, binst)
        HudSet(HUD.shield, sleft, player)

        if HUD.prisontick ~= nil then
            HUD.prisontick(now, player)
        end

        if next(HUD.portals) == nil and next(HUD.bridges) == nil and next(HUD.prisons) == nil and HUD.shieldend == nil and HUD.task ~= nil then
            HUD.task:Cancel()
            HUD.task = nil
        end
    end

    local function HudKick()
        local player = ThePlayer
        if player == nil then
            return
        end
        if HUD.task ~= nil and HUD.owner == player and player:IsValid() then
            return
        end
        HUD.owner = player
        HUD.task = player:DoPeriodicTask(0.05, function() pcall(HudTick) end)
    end

    local function HudShield(endt)
        HUD.shieldend = endt
        if endt ~= nil then
            HudKick()
        end
    end

    local function PortalSeen(inst, left)
        HUD.portals[inst] = GetTime() + left
        HudKick()
    end
    local function BridgeSeen(inst, left)
        HUD.bridges[inst] = GetTime() + left
        HudKick()
    end

    if HUD_ON then

        WDC.prefabpostinit("pocketwatch_portal_entrance", function(inst)
            inst:DoTaskInTime(0, function(i)
                if not i:IsValid() then
                    return
                end
                local tm = i.components ~= nil and i.components.timer or nil
                if tm ~= nil then
                    -- host: timer asli portal
                    local left = tm:GetTimeLeft("closeportal")
                    if left ~= nil and left > 0 then
                        PortalSeen(i, left)
                    end
                elseif i._islighton ~= nil and i._islighton:value() == false then
                    -- client: portal baru (lampunya dinyalakan server 10 frame setelah spawn)
                    PortalSeen(i, PORTAL_DUR)
                end
            end)
        end)
        -- Area Napsack (sleepcloud dan sleepcloud_lunar): tiap awan punya hitung mundur sendiri (client-only)
        do
            local CLOUD = { set = {}, task = nil, owner = nil,
                slots = { { dy = 0 }, { dy = 0 }, { dy = 0 }, { dy = 0 } } }   -- maksimal 4 teks sekaligus; dy = 0 -> teks di titik pusat awan (positif = turun, negatif = naik)

            CLOUD.tick = function()
                local now = GetTime()
                local player = ThePlayer
                local list = {}
                for inst, endt in pairs(CLOUD.set) do
                    local l = endt - now
                    if l <= 0 or not inst:IsValid() then
                        CLOUD.set[inst] = nil
                    elseif player ~= nil then
                        local dsq = player:GetDistanceSqToInst(inst)
                        if dsq <= PORTAL_RANGE_SQ then
                            list[#list + 1] = { inst = inst, left = l, dsq = dsq }
                        end
                    end
                end
                if #list > 1 then
                    table.sort(list, function(a, b) return a.dsq < b.dsq end)   -- awan terdekat diprioritaskan
                end
                for i = 1, #CLOUD.slots do
                    local e = list[i]
                    if e ~= nil then
                        HudSet(CLOUD.slots[i], e.left, e.inst)
                    else
                        HudSet(CLOUD.slots[i], nil, nil)
                    end
                end
                if next(CLOUD.set) == nil and CLOUD.task ~= nil then
                    CLOUD.task:Cancel()
                    CLOUD.task = nil
                end
            end

            CLOUD.seen = function(inst, left)
                CLOUD.set[inst] = GetTime() + left
                local player = ThePlayer
                if player == nil then
                    return
                end
                if CLOUD.task ~= nil and CLOUD.owner == player and player:IsValid() then
                    return
                end
                if CLOUD.task ~= nil then
                    CLOUD.task:Cancel()
                end
                CLOUD.owner = player
                CLOUD.task = player:DoPeriodicTask(0.1, function() pcall(CLOUD.tick) end)
            end

            for _, pname in ipairs({ "sleepcloud", "sleepcloud_lunar" }) do
                WDC.prefabpostinit(pname, function(inst)
                    if TheNet:IsDedicated() then
                        return
                    end
                    inst:DoTaskInTime(0, function(i)
                        if not i:IsValid() then
                            return
                        end
                        local tm = i.components ~= nil and i.components.timer or nil
                        if tm ~= nil then
                            -- host: timer asli awan
                            local left = tm:GetTimeLeft("disperse")
                            if left ~= nil and left > 0 then
                                CLOUD.seen(i, left)
                            end
                        elseif i._state ~= nil and i._state:value() == 0 then
                            -- client: awan baru (state 0 = animasi muncul); awan lama saat baru masuk server tidak diberi timer
                            local d = TUNING.SLEEPBOMB_DURATION
                            if type(d) == "number" and d > 0 then
                                CLOUD.seen(i, d)
                            end
                        end
                    end)
                end)
            end
        end

        -- Jembatan vine Charlie (perkiraan client): tiap petak = 1 efek vine_bridge_fx, hitungan dari saat efek muncul
        local BRIDGE_MEM = {}
        local BRIDGE_TAIL = 2.0                                -- 18 + 2 = 20 dtk: batas jembatan masih bisa dipakai (animasi hancur ±1,5 dtk sesudahnya hanya visual)
        WDC.prefabpostinit("vine_bridge_fx", function(inst)
            local loading = POPULATING                         -- efek dari save di host: bukan jembatan baru
            inst:DoTaskInTime(0, function(i)
                local now = GetTime()
                if loading or not i:IsValid() or now < 6 then  -- < 6 dtk: efek yang ikut terkirim saat baru masuk server
                    return
                end
                local d = TUNING.VINEBRIDGE_DURATION
                if type(d) ~= "number" or d <= 0 then
                    return
                end
                d = d + BRIDGE_TAIL                            -- + masa goyang dan hancur (terukur dari log)
                local x, _, z = i.Transform:GetWorldPosition()
                local key = string.format("%d,%d", math.floor(x + 0.5), math.floor(z + 0.5))
                local endt = BRIDGE_MEM[key]
                if endt == nil or endt <= now then
                    endt = now + d
                    BRIDGE_MEM[key] = endt                      -- efek yang muncul lagi di petak sama memakai waktu akhir yang sama
                end
                BridgeSeen(i, endt - now)
                i.cp_born = now
                i:ListenForEvent("onremove", function()
                    if (WDC.bridgelogs or 0) < 3 then
                        WDC.bridgelogs = (WDC.bridgelogs or 0) + 1
                        WDC.ilog(string.format("[Item Status Display] vine bridge fx: hidup %.1f detik (perkiraan %.1f)", GetTime() - i.cp_born, d))
                    end
                end)
            end)
        end)
        -- ===== Shadow Prison (mantra Waxwell): satu hitung mundur per jenis mob (boss / pemain / biasa) =====
        local PZ_JOIN_SQ = 12 * 12        -- pilar sedekat ini dan muncul berdekatan dianggap satu mantra
        local PZ_WINDOW = 1.5             -- detik: satu mantra memunculkan pilar selama ~1,25 dtk (gelombang tiap 0,25 dtk)
        local PZ_SETTLE = 1.3             -- teks baru tampil setelah semua target satu mantra terdaftar
        local PZ_LAG = 0.9                -- pilar terakhir baru mulai menghitung <1 dtk setelah muncul
        local PZ_WARN = 2.5               -- WARNING_TIME di shadow_pillar.lua (pilar goyang di 2,5 dtk terakhir)
        local PZ_BELOW = 45               -- piksel di bawah kaki mob bila hanya satu mob yang terkurung
        local PZ_STACK = 34               -- jarak antar baris bila satu mantra mengurung beberapa jenis mob
        local PZ_MAXLINES = 6             -- maksimal teks penjara tampil bersamaan (terdekat dulu)
        local PZ_COLS = {
            boss = { 1, 0.55, 0.25, 1 },  -- jingga: boss (epic)
            player = { 0.5, 0.85, 1, 1 }, -- biru muda: pemain
            normal = { 1, 1, 1, 1 },      -- putih: mob biasa
        }
        local PZ_ORDER = { "boss", "player", "normal" }
        local PZ_MUST = { "locomotor" }
        local PZ_NO = { "INLIMBO", "FX" }
        local PZ_SPELL = nil              -- titik mantra terakhir {x, z, t}
        HUD.pz = HUD.pz or {}

        local function PZClass(tgt)
            if tgt:HasTag("epic") then
                return "boss"
            elseif tgt:HasTag("player") then
                return "player"
            end
            return "normal"
        end

        local function PZDur(cls)
            if cls == "boss" then
                return TUNING.SHADOW_PILLAR_DURATION_BOSS or 12
            elseif cls == "player" then
                return TUNING.SHADOW_PILLAR_DURATION_PLAYER or 6
            end
            return TUNING.SHADOW_PILLAR_DURATION or 24
        end

        -- target pilar: host dari entitytracker, client dari net var server (bila mod aktif di server)
        local function PZPillarTarget(p)
            local et = p.components ~= nil and p.components.entitytracker or nil
            if et ~= nil then
                return et:GetEntity("target")
            end
            if p.cp_tgt ~= nil then
                local ok, t = pcall(function() return p.cp_tgt:value() end)
                if ok then
                    return t
                end
            end
            return nil
        end

        -- sisa detik pilar: host dari timer asli, client dari net var server. nil = tidak diketahui (perkiraan dipakai)
        local function PZPillarLeft(p, now, D)
            local tm = p.components ~= nil and p.components.timer or nil
            if tm ~= nil then
                local l = tm:GetTimeLeft("lifetime")
                if l ~= nil then
                    return l
                end
                local dl = tm:GetTimeLeft("delay")
                if dl ~= nil then
                    return dl + D
                end
                return 0
            end
            if p.cp_left ~= nil then
                local ok, v = pcall(function() return p.cp_left:value() end)
                if ok and type(v) == "number" then
                    if v ~= p.cp_lv then
                        p.cp_lv, p.cp_la = v, now
                    end
                    if v > 0 then
                        p.cp_seen = true
                        return v / 10 - (now - p.cp_la)
                    elseif p.cp_seen then
                        return 0
                    end
                end
            end
            return nil
        end

        -- sisa detik satu target (nil/<=0 = sudah bebas)
        local function PZUnitLeft(u, now)
            local best = nil
            for p in pairs(u.pillars) do
                local l = PZPillarLeft(p, now, u.D)
                if l ~= nil and (best == nil or l > best) then
                    best = l
                end
            end
            local est = u.endt - now
            if best ~= nil then
                if best <= 0 then
                    return nil
                end
                u.exact = true
                -- sebentar setelah muncul, sebagian pilar belum mulai menghitung: pakai yang lebih besar
                if not u.old and now - u.born < 1.4 and est > best then
                    return est
                end
                return best
            end
            if u.exact then
                return nil
            end
            -- perkiraan client (server tanpa mod): pilar goyang = 2,5 dtk terakhir, selaraskan bila pecah lebih cepat
            if not u.shaken then
                local p = next(u.pillars)
                if p ~= nil and p:IsValid() and p.AnimState ~= nil then
                    for v = 1, 6 do
                        if p.AnimState:IsCurrentAnimation("shake" .. v) then
                            u.shaken = true
                            local implied = now + PZ_WARN + PZ_LAG * 0.5
                            if u.endt - implied > 0.7 then
                                u.endt = implied
                            end
                            break
                        end
                    end
                end
            end
            return est
        end

        local function PZAssign(c, p, tgt)
            local u = c.units[tgt]
            if u == nil then
                local cls = PZClass(tgt)
                local D = PZDur(cls)
                local born = p.cp_t0 or GetTime()
                u = { tgt = tgt, cls = cls, D = D, pillars = {}, born = born, endt = born + D + PZ_LAG }
                c.units[tgt] = u
                c.nunits = c.nunits + 1
            end
            if p.cp_old then
                u.old = true
            end
            u.pillars[p] = true
            p.cp_unit = u
        end

        -- cadangan (server tanpa mod): cari mob yang dikelilingi pilar sesuai rumus cincin di shadow_pillar.lua
        local function PZRing(c)
            local list, sx, sz = {}, 0, 0
            for p in pairs(c.pillars) do
                if p.cp_unit == nil then
                    local x, _, z = p.Transform:GetWorldPosition()
                    list[#list + 1] = { p, x, z }
                    sx, sz = sx + x, sz + z
                end
            end
            if #list < 2 then
                return
            end
            local ok, ents = pcall(TheSim.FindEntities, TheSim, sx / #list, 0, sz / #list, 10, PZ_MUST, PZ_NO)
            if not ok or ents == nil then
                return
            end
            for _, e in ipairs(ents) do
                if e:IsValid() and c.units[e] == nil then
                    local ex, _, ez = e.Transform:GetWorldPosition()
                    local pad = (e:HasTag("epic") and 1) or (e:HasTag("smallcreature") and 0) or 0.75
                    local r = math.max(1, e:GetPhysicsRadius(0) + pad)
                    local num = math.floor(2 * math.pi * r / 1.4 + 0.5)
                    local need = math.max(2, math.floor(num * 0.5))
                    local hit = {}
                    for _, it in ipairs(list) do
                        if it[1].cp_unit == nil then
                            local dx, dz = it[2] - ex, it[3] - ez
                            if math.abs(math.sqrt(dx * dx + dz * dz) - r) <= 0.4 then
                                hit[#hit + 1] = it[1]
                            end
                        end
                    end
                    if #hit >= need then
                        for _, p in ipairs(hit) do
                            PZAssign(c, p, e)
                        end
                    end
                end
            end
        end

        -- titik tengah area mantra: titik klik mantra bila terlihat di client, kalau tidak tengah semua target
        local function PZCenter(c)
            local sp = PZ_SPELL
            if sp ~= nil and math.abs(sp.t - c.born) < 1.5 then
                local dx, dz = sp.x - c.cx, sp.z - c.cz
                if dx * dx + dz * dz < 100 then
                    return sp.x, sp.z
                end
            end
            local minx, maxx, minz, maxz = nil, nil, nil, nil
            for tgt in pairs(c.units) do
                if tgt:IsValid() then
                    local x, _, z = tgt.Transform:GetWorldPosition()
                    if minx == nil then
                        minx, maxx, minz, maxz = x, x, z, z
                    else
                        minx, maxx = math.min(minx, x), math.max(maxx, x)
                        minz, maxz = math.min(minz, z), math.max(maxz, z)
                    end
                end
            end
            if minx ~= nil then
                return (minx + maxx) / 2, (minz + maxz) / 2
            end
            return c.cx, c.cz
        end

        local function PZTick(now, player)
            local lines = {}
            local dead = nil
            for c in pairs(HUD.prisons) do
                local age = now - c.born
                for p in pairs(c.pillars) do
                    if p.cp_unit == nil then
                        local t = PZPillarTarget(p)
                        if t ~= nil and t:IsValid() then
                            PZAssign(c, p, t)
                        end
                    end
                end
                if c.rings < 3 and now >= c.nextring then
                    c.rings = c.rings + 1
                    c.nextring = now + 0.5
                    PZRing(c)
                end
                local best, nalive, single = {}, 0, nil
                for tgt, u in pairs(c.units) do
                    local l = nil
                    if next(u.pillars) ~= nil and tgt:IsValid() then
                        l = PZUnitLeft(u, now)
                    end
                    if l ~= nil and l > 0 then
                        nalive = nalive + 1
                        single = u
                        if best[u.cls] == nil or l > best[u.cls] then
                            best[u.cls] = l
                        end
                    else
                        c.units[tgt] = nil
                    end
                end
                if nalive == 0 then
                    if age > 2.5 then
                        dead = dead or {}
                        dead[#dead + 1] = c
                    end
                elseif age >= PZ_SETTLE then
                    if c.pt == nil or not c.pt:IsValid() then
                        local x, z = c.cx, c.cz
                        if c.nunits == 1 then
                            local tx, _, tz = single.tgt.Transform:GetWorldPosition()
                            x, z = tx, tz
                        else
                            x, z = PZCenter(c)
                        end
                        local d = CreateEntity()
                        d.entity:AddTransform()
                        d.persists = false
                        d.Transform:SetPosition(x, 0, z)
                        c.pt = d
                    elseif c.nunits == 1 then
                        local tx, _, tz = single.tgt.Transform:GetWorldPosition()
                        c.pt.Transform:SetPosition(tx, 0, tz)
                    end
                    local dsq = player ~= nil and player:GetDistanceSqToInst(c.pt) or 0
                    if dsq <= PORTAL_RANGE_SQ then
                        local n = 0
                        for _, cls in ipairs(PZ_ORDER) do
                            if best[cls] ~= nil then
                                n = n + 1
                            end
                        end
                        local i = 0
                        for _, cls in ipairs(PZ_ORDER) do
                            if best[cls] ~= nil then
                                i = i + 1
                                lines[#lines + 1] = {
                                    c = c, cls = cls, left = best[cls], dsq = dsq,
                                    dy = (c.nunits == 1 and PZ_BELOW or 0) + (i - (n + 1) / 2) * PZ_STACK,
                                }
                            end
                        end
                    end
                end
            end
            if #lines > 1 then
                table.sort(lines, function(a, b) return a.dsq < b.dsq end)
            end
            local pz = HUD.pz
            for i = 1, PZ_MAXLINES do
                local l = lines[i]
                if l ~= nil then
                    local slot = pz[i]
                    if slot == nil then
                        slot = { dy = 0 }
                        pz[i] = slot
                    end
                    HudSet(slot, l.left, l.c.pt, PZ_COLS[l.cls], l.dy)
                elseif pz[i] ~= nil then
                    HudSet(pz[i], nil, nil)
                end
            end
            if dead ~= nil then
                for _, c in ipairs(dead) do
                    HUD.prisons[c] = nil
                    if c.pt ~= nil and c.pt:IsValid() then
                        c.pt:Remove()
                    end
                end
            end
        end
        HUD.prisontick = PZTick

        local function PZSeen(p)
            local now = GetTime()
            local x, _, z = p.Transform:GetWorldPosition()
            local c = nil
            for k in pairs(HUD.prisons) do
                if now - k.born < PZ_WINDOW then
                    local dx, dz = k.cx - x, k.cz - z
                    if dx * dx + dz * dz < PZ_JOIN_SQ then
                        c = k
                        break
                    end
                end
            end
            if c == nil then
                c = { born = now, cx = x, cz = z, minx = x, maxx = x, minz = z, maxz = z,
                    pillars = {}, units = {}, nunits = 0, rings = 0, nextring = now + 0.6 }
                HUD.prisons[c] = true
            else
                c.minx, c.maxx = math.min(c.minx, x), math.max(c.maxx, x)
                c.minz, c.maxz = math.min(c.minz, z), math.max(c.maxz, z)
                c.cx, c.cz = (c.minx + c.maxx) / 2, (c.minz + c.maxz) / 2
            end
            p.cp_t0 = now
            c.pillars[p] = true
            p:ListenForEvent("onremove", function()
                c.pillars[p] = nil
                if p.cp_unit ~= nil then
                    p.cp_unit.pillars[p] = nil
                end
            end)
            HudKick()
        end

        WDC.prefabpostinit("shadow_pillar_spell", function(inst)
            inst:DoTaskInTime(0, function(i)
                if i:IsValid() then
                    local x, _, z = i.Transform:GetWorldPosition()
                    PZ_SPELL = { x = x, z = z, t = GetTime() }
                end
            end)
        end)

        WDC.prefabpostinit("shadow_pillar", function(inst)
            local loading = POPULATING
            inst:DoTaskInTime(0, function(i)
                if not i:IsValid() or i.AnimState == nil then
                    return
                end
                -- pilar yang sudah memutar idle/shake saat pertama terlihat: penjara lama (bukan baru dimunculkan)
                local old = false
                for v = 1, 6 do
                    if i.AnimState:IsCurrentAnimation("idle" .. v) or i.AnimState:IsCurrentAnimation("shake" .. v) then
                        old = true
                        break
                    end
                end
                local exact = (i.components ~= nil and i.components.timer ~= nil) or i.cp_left ~= nil
                if not exact and (old or loading or GetTime() < 6) then
                    return      -- tanpa data server, sisa waktu penjara lama tidak bisa diketahui
                end
                i.cp_old = old
                PZSeen(i)
            end)
        end)
    end

    local function ClassifiedOf(item)
        local rep = item ~= nil and item.replica ~= nil and item.replica.inventoryitem or nil
        return rep ~= nil and rep.classified or nil
    end
    local function WinonaDur(key)
        local sk = TUNING.SKILLS
        local d = sk ~= nil and sk.WINONA ~= nil and sk.WINONA[key] or nil
        if type(d) == "number" and d > 0 then
            return d
        end
        return nil
    end

    -- Status cooldown dari net var server (hanya on/off). Perkiraan sisa waktu dihitung dari saat status berpindah ke "on".
    -- Pengamatan pertama tidak diketahui sisa waktunya, jadi tidak ditampilkan sampai siklus berikutnya.
    -- Inspectacles: status on/off dari net var item bisa berkedip saat item dipindah, di-drop, atau dipasang ulang.
    -- Karena itu perkiraan disimpan per jenis item (bukan di item), dan selama perkiraan masih berjalan kedipan
    -- status diabaikan. Timer baru hanya dimulai setelah status "off" terlihat bertahan, lalu berubah ke "on".
    local INSP_ST = {}

    -- Checkpoint cooldown Winona (Roseglasses dan Inspectacles). Game hanya memberi status on/off, sisa waktunya
    -- perkiraan di memori, dan memori hilang saat keluar dunia. Padahal dunia dimuat ulang dari save terakhir (awal hari)
    -- dengan cooldown yang masih jalan. Jadi sisa waktu dicatat ke file setiap hari baru (saat game menyimpan), lalu
    -- dipakai lagi saat status "on" terlihat pertama kali di sesi berikutnya (hanya bila hari-nya sama dengan save).
    local CK = { data = {}, used = {}, ready = false, last = nil, file = nil, t0 = 0 }

    local function CkFile()
        if CK.file == nil then
            local sid = nil
            pcall(function() sid = TheNet:GetSessionIdentifier() end)
            if type(sid) ~= "string" or sid == "" then
                pcall(function() sid = TheWorld.meta.session_identifier end)
            end
            if type(sid) ~= "string" or sid == "" then
                sid = "default"
            end
            CK.file = "itemstatusdisplay_cd_" .. (sid:gsub("[^%w_%-]", "_"))
        end
        return CK.file
    end

    local function CkLoad()
        TheSim:GetPersistentString(CkFile(), function(success, str)
            if success and type(str) == "string" then
                for line in str:gmatch("[^\n]+") do
                    local k, cy, rem = line:match("^(.-)|(%d+)|([%d%.]+)$")
                    cy = tonumber(cy)
                    rem = tonumber(rem)
                    if k ~= nil and cy ~= nil and rem ~= nil then
                        CK.data[k] = { cy = cy, rem = rem }
                    end
                end
                CK.last = str
            end
            CK.t0 = GetTime()                           -- saat dunia dimuat: dasar menghitung waktu yang sudah berjalan
            CK.ready = true
        end)
    end

    -- Sisa waktu tersimpan untuk key ini (sekali per sesi), dikurangi waktu yang sudah berjalan sejak dunia dimuat.
    -- nil bila tidak ada / hari-nya belum cocok (data dunia di client kadang belum sinkron: dicoba lagi nanti).
    local function CkRestore(key)
        local e = CK.data[key]
        if e == nil or CK.used[key] then
            return nil
        end
        local cy = nil
        pcall(function() cy = TheWorld.state.cycles end)
        if cy ~= e.cy then
            return nil
        end
        CK.used[key] = true
        local r = e.rem - (GetTime() - CK.t0)
        if r > 1 then
            WDC.ilog(string.format("[Item Status Display] cooldown checkpoint %s dipulihkan: sisa %.1f detik", key, r))
            return r
        end
        return nil
    end

    -- Jendela pemulihan habis: catat alasannya di log (hanya bila ada data tersimpan).
    local function CkGiveUp(key)
        if CK.used[key] then
            return
        end
        CK.used[key] = true
        local e = CK.data[key]
        if e ~= nil then
            local cy = nil
            pcall(function() cy = TheWorld.state.cycles end)
            WDC.ilog(string.format("[Item Status Display] cooldown checkpoint %s tidak dipakai: tersimpan sisa %s hari %s, sekarang hari %s",
                key, tostring(e.rem), tostring(e.cy), tostring(cy)))
        end
    end

    local function CkSnap()
        local cy = nil
        pcall(function() cy = TheWorld.state.cycles end)
        if type(cy) ~= "number" or not CK.ready then
            return
        end
        local now = GetTime()
        local lines = {}
        local function add(key, e)
            local old = CK.data[key]
            if e ~= nil and e - now > 1 then
                lines[#lines + 1] = string.format("%s|%d|%.1f", key, cy, e - now)
            elseif old ~= nil and not CK.used[key] then
                -- belum sempat dipulihkan di sesi ini: data lama jangan sampai hilang
                lines[#lines + 1] = string.format("%s|%d|%.1f", key, old.cy, old.rem)
            end
        end
        local p = ThePlayer
        add("ROSEGLASSES_COOLDOWNTIME", p ~= nil and p.cp_wend or nil)
        local st = INSP_ST.inspectacleshat
        add("INSPECTACLES_COOLDOWNTIME", st ~= nil and st.e or nil)
        table.sort(lines)
        local str = table.concat(lines, "\n")
        if str ~= CK.last then
            CK.last = str
            SavePersistentString(CkFile(), str, false)
            WDC.ilog("[Item Status Display] cooldown checkpoint disimpan: " .. (str == "" and "(kosong)" or (str:gsub("\n", " ; "))))
        end
    end

    if WDC.simpostinit ~= nil then
        WDC.simpostinit(function()
            if TheNet:IsDedicated() then
                return
            end
            pcall(CkLoad)
            pcall(function()
                TheWorld:WatchWorldState("cycles", function() pcall(CkSnap) end)
            end)
        end)
    end

    local function InspCd(prefab, on, key)
        local st = INSP_ST[prefab]
        if st == nil then
            st = { ckwait = true }
            INSP_ST[prefab] = st
        end
        local now = GetTime()
        if st.seen == nil or now - st.seen > 1.5 then
            st.offt = nil                               -- pengamatan terputus: masa "off" dihitung ulang
        end
        st.seen = now
        -- awal sesi: bila cooldown masih jalan, pulihkan sisa waktu dari checkpoint. Dicoba berulang selama 15 detik
        -- karena status item dan data hari dari server kadang baru sinkron beberapa saat setelah dunia dimuat.
        if st.ckwait and CK.ready then
            if st.ckt == nil then
                st.ckt = now
            end
            local d = WinonaDur(key)
            if on and d ~= nil and st.e == nil then
                local r = CkRestore(key)
                if r ~= nil then
                    if r > d then
                        r = d
                    end
                    st.e = now + r
                    st.tot = d
                    st.was = true
                    st.ckwait = false
                end
            end
            if st.ckwait and now - st.ckt > 15 then
                st.ckwait = false
                CkGiveUp(key)
            end
        end
        if st.e ~= nil then
            local rem = st.e - now
            if rem >= MIN_END then
                return rem, st.tot
            end
            st.e = nil
        end
        if not on then
            if st.offt == nil then
                st.offt = now
            end
            if now - st.offt >= 1.5 then
                st.was = false                          -- siap dipakai terkonfirmasi
            end
            return nil
        end
        st.offt = nil
        if st.was == false then
            st.was = true
            local d = WinonaDur(key)
            if d ~= nil then
                st.e = now + d
                st.tot = d
                return d, d
            end
        end
        return nil
    end

    local function WinonaCd(holder, on, key)
        if holder.cp_on == nil then
            holder.cp_on = on
            holder.cp_ckwait = true
        end
        -- awal sesi: bila cooldown masih jalan, pulihkan sisa waktu dari checkpoint (dicoba berulang selama 15 detik)
        if holder.cp_ckwait and CK.ready then
            local now = GetTime()
            if holder.cp_ckt == nil then
                holder.cp_ckt = now
            end
            local d = WinonaDur(key)
            if on and d ~= nil and holder.cp_wend == nil then
                local r = CkRestore(key)
                if r ~= nil then
                    if r > d then
                        r = d
                    end
                    holder.cp_wend = now + r
                    holder.cp_wtotal = d
                    holder.cp_ckwait = nil
                end
            end
            if holder.cp_ckwait and now - holder.cp_ckt > 15 then
                holder.cp_ckwait = nil
                CkGiveUp(key)
            end
        end
        if on then
            if not holder.cp_on then
                local d = WinonaDur(key)
                if d ~= nil then
                    holder.cp_wend = GetTime() + d
                    holder.cp_wtotal = d
                end
            end
        else
            holder.cp_wend = nil
        end
        holder.cp_on = on
        local dl = holder.cp_wend
        if dl ~= nil then
            local rem = dl - GetTime()
            if rem >= MIN_END then
                return rem, holder.cp_wtotal
            end
        end
        return nil
    end

    -- sisa detik timer dan total durasinya (total hanya untuk (b)/(c)); nil bila tidak ada timer
    local function Remaining(item)
        if item == nil then
            return nil
        end
        -- Perisai Wigfrid: cooldown biasa (10 detik) sampai perisai berhasil menangkis. Setelah tangkisan berhasil
        -- (game membuat cooldown melompat ke sisa 3 detik), timer diganti sisa jendela tangkisan (efek block).
        if item.prefab == "wathgrithr_shield" then
            local cs = ClassifiedOf(item)
            if cs ~= nil and cs.recharge ~= nil and cs.rechargetime ~= nil then
                local okw, wr, wt = pcall(function() return cs.recharge:value(), cs.rechargetime:value() end)
                if okw and type(wr) == "number" and type(wt) == "number" then
                    if wr >= 180 or wt <= 0 then
                        -- siap dipakai: reset
                        item.cp_plast = nil
                        item.cp_pstart = nil
                        item.cp_pparried = nil
                        return nil
                    end
                    local cur = cs._recharge
                    if type(cur) ~= "number" then
                        cur = wr
                    end
                    local elapsed = cur / 180 * wt
                    local full = TUNING.WATHGRITHR_SHIELD_COOLDOWN or 10
                    local now = GetTime()
                    if wt < full - 0.01 then
                        -- cooldown pendek (2 detik saat dipasang) bukan tangkisan: tampilan cooldown biasa
                        item.cp_plast = nil
                        item.cp_pstart = nil
                        item.cp_pparried = nil
                    else
                        local last = item.cp_plast
                        if item.cp_pstart == nil or last == nil or cur < last - 10 then
                            -- cooldown baru dimulai: jendela tangkisan dimulai sekarang dikurangi waktu berjalan
                            item.cp_pstart = now - elapsed
                            item.cp_pparried = nil
                        end
                        item.cp_plast = cur
                        local win = TUNING.WATHGRITHR_SHIELD_PARRY_DURATION or 1
                        pcall(function()
                            local sk = ThePlayer ~= nil and ThePlayer.components ~= nil and ThePlayer.components.skilltreeupdater or nil
                            local tk = TUNING.SKILLS ~= nil and TUNING.SKILLS.WATHGRITHR or nil
                            if sk ~= nil and tk ~= nil and tk.SHIELD_PARRY_DURATION_MULT ~= nil
                                    and sk:IsActivated("wathgrithr_arsenal_shield_2") then
                                win = win * tk.SHIELD_PARRY_DURATION_MULT
                            end
                        end)
                        local adj = 0   -- koreksi detik: positif = timer lebih lama, negatif = lebih cepat habis
                        local wend = item.cp_pstart + win + adj
                        -- tangkisan berhasil = cooldown melompat jauh melebihi waktu yang benar-benar berjalan
                        if not item.cp_pparried and now < wend and elapsed > (now - item.cp_pstart) + 0.6 then
                            item.cp_pparried = true
                        end
                        if item.cp_pparried then
                            local rem = wend - now
                            if rem >= MIN_SHOW then
                                return rem, nil, win
                            end
                            return nil   -- (*) jendela tangkisan selesai: angka disembunyikan (meter biru bawaan tetap berjalan)
                        end
                        -- belum ada tangkisan berhasil: lanjut ke tampilan cooldown biasa di bawah
                    end
                end
            end
        end
        -- (a) cooldown dari server (rechargeable): pocket watch dan item sejenis
        local c = ClassifiedOf(item)
        local cdkeep = false
        if c ~= nil and c.recharge ~= nil and c.rechargetime ~= nil then
            local ok, r, t = pcall(function() return c.recharge:value(), c.rechargetime:value() end)
            if ok and type(r) == "number" and type(t) == "number" and r < 180 and t > 0 then
                cdkeep = true
                local cur = c._recharge
                if type(cur) ~= "number" then
                    cur = r
                end
                local rem = (180 - cur) / 180 * t
                -- Waktu selesai disimpan di item sebagai waktu game absolut (jam game berhenti saat pause, dan tetap
                -- benar walau tile dibuat ulang). Nilai dari game hanya boleh MEMAJUKAN waktu selesai, tidak pernah
                -- memundurkannya: loncatan naik setelah pause diabaikan, dan hitungan tetap jalan walau nilai game diam.
                local now = GetTime()
                local e = now + rem
                local an = item.cp_cdan
                if an ~= nil and an.t == t and an.e > now + 0.5 then
                    if e > an.e then
                        e = an.e
                    end
                    an.e = e
                else
                    item.cp_cdan = { e = e, t = t }
                end
                rem = e - now
                if rem >= MIN_SHOW then
                    return rem, nil, t
                end
            end
        end
        if not cdkeep then
            item.cp_cdan = nil                          -- item siap dipakai: cooldown berikutnya mulai dari nilai baru
        end
        -- (d) Winona: Roseglasses (net bool di pemain) dan Inspectacles (signallevel == 1). Sisa waktu perkiraan client.
        if ROSE[item.prefab] then
            local pc = ThePlayer ~= nil and ThePlayer.player_classified or nil
            local nv = pc ~= nil and pc.roseglasses_cooldown or nil
            if nv ~= nil then
                local ok, on = pcall(function() return nv:value() end)
                if ok then
                    local rem, tot = WinonaCd(ThePlayer, on == true, "ROSEGLASSES_COOLDOWNTIME")
                    if rem ~= nil then
                        return rem, tot, tot
                    end
                end
            end
        elseif INSP[item.prefab] and item.signallevel ~= nil then
            local ok, lv = pcall(function() return item.signallevel:value() end)
            if ok and type(lv) == "number" then
                if WDC.logmode >= 1 and item.cp_lvlog ~= lv then
                    item.cp_lvlog = lv
                    print("[Item Status Display] inspectacles signallevel = " .. tostring(lv))
                end
                local rem, tot = InspCd(item.prefab, lv == 1, "INSPECTACLES_COOLDOWNTIME")
                if rem ~= nil then
                    return rem, tot, tot
                end
            end
        end
        -- (b) cooldown perkiraan client (Bone Armor)
        local dl = item.cp_cdend
        if dl ~= nil then
            local rem = dl - GetTime()
            if rem >= MIN_END then
                return rem, item.cp_cdtotal, item.cp_cdtotal
            end
            item.cp_cdend = nil
        end
        -- (c) perisai Thulecite Crown: ada selama item bertag forcefield
        if SHIELD[item.prefab] then
            local ok, has = pcall(function() return item:HasTag("forcefield") end)
            if ok and has then
                if item.cp_shieldend == nil then
                    local d = TUNING.ARMOR_RUINSHAT_DURATION
                    if type(d) ~= "number" or d <= 0 then
                        d = 4
                    end
                    item.cp_shieldend = GetTime() + d
                    item.cp_shieldtotal = d
                    if not WDC.shieldlogged then
                        WDC.shieldlogged = true
                        WDC.ilog("[Item Status Display] perisai " .. tostring(item.prefab) .. " terdeteksi (tag forcefield)")
                    end
                end
                local rem = item.cp_shieldend - GetTime()
                if rem >= MIN_END then
                    return rem, item.cp_shieldtotal, item.cp_shieldtotal, true
                end
            else
                local se = item.cp_shieldend
                item.cp_shieldend = nil
                if se ~= nil then
                    -- perisai selesai: cooldown ruinshat (TUNING.ARMOR_RUINSHAT_COOLDOWN) dimulai dari akhir perisai,
                    -- ditampilkan lewat jalur cooldown biasa (b): biru/putih, bukan hijau
                    local cd = TUNING.ARMOR_RUINSHAT_COOLDOWN
                    if type(cd) == "number" and cd > 0 then
                        local start = math.min(GetTime(), se)
                        if start + cd - GetTime() >= MIN_END then
                            item.cp_cdend = start + cd
                            item.cp_cdtotal = cd
                        end
                    end
                end
            end
        end
        return nil
    end

    local function Ensure(self)
        if self.cp_cd ~= nil then
            return self.cp_cd
        end
        local w, h = 64, 64
        if self.image ~= nil and self.image.GetSize ~= nil then
            local ok, pw, ph = pcall(self.image.GetSize, self.image)
            if ok and type(pw) == "number" and pw > 0 and type(ph) == "number" and ph > 0 then
                w, h = pw, ph
            end
        end
        local ok, tx = pcall(function()
            local size = CD_TXT
            local rh = size + 4
            local t = self:AddChild(Text(NUMBERFONT, size))
            t:SetClickable(false)
            t:SetRegionSize(w * 2, rh)
            t:SetHAlign(ANCHOR_MIDDLE)
            t:SetPosition(CdX(size), -h / 2 + rh / 2 + 2, 0)    -- tengah bawah, di atas ikon
            t:SetColour(1, 1, 1, 1)
            t:Hide()
            return t
        end)
        self.cp_cd = ok and { txt = tx, h = h, rh = CD_TXT + 4 } or false
        return self.cp_cd
    end

    -- Meter recharge (UIAnim recharge_meter bawaan game): frame di belakang ikon, isi biru/hijau di depan ikon.
    local function EnsureMeter(self, item)
        if self.cp_meter ~= nil then
            return self.cp_meter
        end
        if UIAnim == nil then
            self.cp_meter = false
            return false
        end
        local col = BONUS[item.prefab] and COLS.bonus or COLS.cooldown
        local ok, mt = pcall(function()
            local frame = self:AddChild(UIAnim())
            local fa = frame:GetAnimState()
            fa:SetBank("recharge_meter")
            fa:SetBuild("recharge_meter")
            fa:PlayAnimation("frame")
            fa:AnimateWhilePaused(false)
            fa:SetMultColour(col.frame[1], col.frame[2], col.frame[3], col.frame[4])
            frame:SetClickable(false)
            frame:MoveToBack()
            frame:Hide()

            local rec = self:AddChild(UIAnim())
            local ra = rec:GetAnimState()
            ra:SetBank("recharge_meter")
            ra:SetBuild("recharge_meter")
            ra:SetMultColour(col.rec[1], col.rec[2], col.rec[3], col.rec[4])
            ra:AnimateWhilePaused(false)
            rec:SetClickable(false)
            rec:Hide()
            return { frame = frame, rec = rec, col = col }
        end)
        self.cp_meter = ok and mt or false
        -- teks timer harus tetap di atas meter
        local m = self.cp_cd
        if self.cp_meter and m and m.txt ~= nil then
            m.txt:MoveToFront()
        end
        return self.cp_meter
    end

    -- Kilau putih di akhir, sama seperti bawaan game (anim frame_pst, warna putih lalu dikembalikan saat animover).
    local function Shine(mt)
        local ra = mt.rec:GetAnimState()
        mt.frame:Hide()
        mt.rec:Show()
        ra:PlayAnimation("frame_pst")
        ra:SetMultColour(1, 1, 1, 1)
        mt.shining = true
        if not mt.fin then
            mt.fin = function()
                if mt.shining then
                    mt.shining = false
                    ra:SetMultColour(mt.col.rec[1], mt.col.rec[2], mt.col.rec[3], mt.col.rec[4])
                end
            end
            mt.rec.inst:ListenForEvent("animover", mt.fin)
        end
    end

    local function HideDurability(self)
        if self.percent ~= nil then
            self.percent:Hide()
        end
        if HideBar ~= nil then
            pcall(HideBar, self)
        end
    end

    -- gambar ulang durability dari persen terakhir yang diterima client
    local function Repaint(self)
        local c = ClassifiedOf(self.item)
        if c == nil or c.percentused == nil then
            return
        end
        local ok, pu = pcall(function() return c.percentused:value() end)
        if ok and type(pu) == "number" and pu ~= 255 then
            pcall(function() self:SetPercent(pu / 100) end)
        end
    end

    -- Menggambar timer; mengembalikan true selama masih ada timer (supaya polling berlanjut).
    local function Paint(self)
        local item = self.item
        local rem, total, dur, isshield = nil, nil, nil, nil
        if not self.dragging then
            rem, total, dur, isshield = Remaining(item)
        end
        -- perisai Thulecite Crown: hitung mundur di HUD atas hotbar, bukan di ikon
        if HUD_ON and item ~= nil and SHIELD[item.prefab] then
            HudShield(isshield and item.cp_shieldend or nil)
            if isshield then
                rem = nil
            end
        end
        if rem == nil then
            local m = self.cp_cd
            if m and m.shown then
                m.shown = false
                m.str = nil
                m.txt:Hide()
            end
            local mt = self.cp_meter
            if mt and mt.active then
                mt.active = false
                if self.dragging then
                    mt.frame:Hide()
                    mt.rec:Hide()
                else
                    Shine(mt)
                end
            end
            if self.cp_cdhid then
                self.cp_cdhid = nil
                if not self.dragging then
                    -- game tidak memanggil Show sendiri setelah teks disembunyikan, jadi tampilkan lagi di sini
                    -- lalu gambar ulang nilainya (SetPercent menerapkan aturan sembunyi di 100% dan mode Bar)
                    if self.percent ~= nil and displaymode ~= 2 then
                        self.percent:Show()
                    end
                    Repaint(self)
                end
            end
            return false
        end

        local m = Ensure(self)
        if not m then
            return false
        end
        -- posisi teks (tengah / bawah ikon) mengikuti pengaturan; format lewat FormatCd
        local barmode = displaymode == 2
        if rem >= MIN_SHOW then
            local str = FormatCd(rem)
            if str ~= m.str then
                m.str = str
                m.txt:SetString(str)
            end
            -- teks jam digital (7:20) lebih lebar, jadi sedikit diperkecil; mode di bawah ikon lebih kecil lagi
            local sz = CD_TXT
            if str:find(":") or #str >= 4 then
                sz = CD_COLON                             -- teks m:ss (4 karakter): ukuran sendiri per pengaturan
            end
            if CD_POS ~= 1 then
                sz = sz * 0.8
            end
            sz = math.floor(sz + 0.5)
            if sz ~= m.sz then
                m.sz = sz
                m.txt:SetSize(sz)
                local y = 0
                if CD_POS == 2 then
                    y = -m.h / 2 + sz / 2 + 2             -- bawah ikon
                elseif CD_POS == 3 then
                    y = m.h / 2 - sz / 2 - 2              -- atas ikon
                end
                m.txt:SetPosition(CdX(sz), y, 0)
            end
            if not m.shown then
                m.shown = true
                m.txt:Show()
            end
        elseif m.shown then
            m.shown = false
            m.str = nil
            m.txt:Hide()
        end

        if item ~= nil then
            -- teks cooldown tampil: durability disembunyikan di semua mode (Points, Persen, dan Bar)
            self.cp_cdhid = true
            HideDurability(self)
            -- meter biru/hijau yang menyusut seiring timer
            if total ~= nil and total > 0 then
                local mt = EnsureMeter(self, item)
                if mt then
                    if not mt.active then
                        mt.active = true
                        mt.shining = false
                        mt.frame:GetAnimState():PlayAnimation("frame")
                        mt.rec:GetAnimState():SetMultColour(mt.col.rec[1], mt.col.rec[2], mt.col.rec[3], mt.col.rec[4])
                        mt.frame:Show()
                        mt.rec:Show()
                    end
                    local p = 1 - rem / total
                    if p < 0 then p = 0 end
                    if p > 0.9999 then p = 0.9999 end
                    mt.rec:GetAnimState():SetPercent("recharge", p)
                end
            end
        end
        return true
    end

    local function Tick(self)
        local active = Paint(self)
        local p = self.item ~= nil and self.item.prefab or nil
        local keep = p ~= nil and (SHIELD[p] or ROSE[p] or INSP[p] or p == "wathgrithr_shield")
        if not active and not keep and self.cp_cdtask ~= nil then
            self.cp_cdtask:Cancel()
            self.cp_cdtask = nil
        end
    end

    local function Kick(self)
        if self.cp_cdtask == nil and self.inst ~= nil then
            local period = (self.item ~= nil and HIDE[self.item.prefab]) and POLL_FAST or POLL
            self.cp_cdtask = self.inst:DoPeriodicTask(period, function() pcall(Tick, self) end)
        end
        pcall(Tick, self)
    end

    local function Hook(self)
        local item = self.item
        if self.cp_cdhook or item == nil or self.inst == nil then
            return
        end
        self.cp_cdhook = true
        -- rechargechange dikirim tiap frame selama pengisian; cukup memulai polling bila belum jalan
        local function on()
            if self.cp_cdtask == nil then
                Kick(self)
            end
        end
        self.inst:ListenForEvent("rechargechange", on, item)
        self.inst:ListenForEvent("rechargetimechange", on, item)

        if BONE[item.prefab] then
            local c = ClassifiedOf(item)
            if c ~= nil and c.percentused ~= nil then
                local ok, pu = pcall(function() return c.percentused:value() end)
                if ok and type(pu) == "number" and pu ~= 255 then
                    item.cp_bonelast = pu / 100
                end
            end
            self.inst:ListenForEvent("percentusedchange", function(it, data)
                local p = data ~= nil and data.percent or nil
                if type(p) ~= "number" then
                    return
                end
                local last = it.cp_bonelast
                it.cp_bonelast = p
                -- penurunan besar (satu proc = 6,25%) = perisai baru bereaksi; bahan bakar habis = tanpa cooldown
                if last ~= nil and p < last - 0.02 and p > 0.001 then
                    local cd = TUNING.ARMOR_SKELETON_COOLDOWN
                    if type(cd) == "number" and cd > 0 then
                        it.cp_cdend = GetTime() + cd
                        it.cp_cdtotal = cd
                        if not WDC.bonelogged then
                            WDC.bonelogged = true
                            WDC.ilog("[Item Status Display] bone armor: perisai bereaksi terdeteksi dari penurunan durability")
                        end
                        Kick(self)
                    end
                end
            end, item)
        end
        Kick(self)
    end

    -- Setelah tampilan durability digambar ulang oleh game atau mod, sembunyikan lagi bila timer masih berjalan.
    local _SetPercentCd = ItemTile.SetPercent
    function ItemTile:SetPercent(percent, ...)
        _SetPercentCd(self, percent, ...)
        local it = self.item
        local rr, rsh = nil, nil
        if it ~= nil and not self.dragging then
            local a, b, c, d = Remaining(it)
            rr, rsh = a, d
        end
        if rr ~= nil and not (rsh and HUD_ON) then
            pcall(HideDurability, self)
        end
    end

    local _RefreshCd = ItemTile.Refresh
    function ItemTile:Refresh(...)
        _RefreshCd(self, ...)
        pcall(Hook, self)
    end

    -- Meter bawaan game (jam Wanda, Elding Spear, Battle Rönd, dll) diwarnai putih transparan (gaya 1).
    -- Warna bawaan baru di-reset game ke biru saat kilau selesai, jadi diterapkan lagi tiap cooldown baru mulai.
    if CDSTYLE ~= 2 and ItemTile.SetChargePercent ~= nil then
        local _SetChargeCd = ItemTile.SetChargePercent
        function ItemTile:SetChargePercent(percent, ...)
            _SetChargeCd(self, percent, ...)
            if self.recharge == nil or self.rechargeframe == nil then
                return
            end
            if percent < 1 then
                if not self.cp_rcol then
                    self.cp_rcol = true
                    local col = COLS.cooldown
                    pcall(function()
                        self.rechargeframe:GetAnimState():SetMultColour(col.frame[1], col.frame[2], col.frame[3], col.frame[4])
                        self.recharge:GetAnimState():SetMultColour(col.rec[1], col.rec[2], col.rec[3], col.rec[4])
                    end)
                end
            else
                self.cp_rcol = false
            end
        end
    end
    if WDC.postconstruct ~= nil then
        WDC.postconstruct("widgets/itemtile", function(self)
            if self.inst ~= nil then
                self.inst:DoTaskInTime(0, function() pcall(Hook, self) end)
            end
        end)
    end
end)
if not okcd then
    print("[Item Status Display] modul cooldown gagal dimuat: " .. tostring(errcd))
end

-- ===== Cek nama prefab di tabel manual (sekali saat dunia dimuat, hanya menulis log) ===========================
-- Nama yang tidak ada di game tidak menimbulkan error, item itu hanya jatuh ke tampilan persen. Hasilnya ada di
-- client_log.txt: cari baris "[Item Status Display] cek nama".
if WDC.simpostinit ~= nil then WDC.simpostinit(function()
    if WDC.logmode < 1 then
        return
    end
    local ok, err = pcall(function()
        local P = Prefabs
        if type(P) ~= "table" then
            WDC.ilog("[Item Status Display] cek nama: tabel Prefabs tidak tersedia, dilewati")
            return
        end
        local total = 0
        for _ in pairs(P) do
            total = total + 1
        end
        if total < 300 then
            WDC.ilog("[Item Status Display] cek nama: hanya " .. total .. " prefab terdaftar, dilewati (daftar belum lengkap)")
            return
        end
        local lists = {
            { "MAXPOINTS_OVERRIDE", MAXPOINTS_OVERRIDE }, { "PERCENT_ONLY", PERCENT_ONLY }, { "POINTS_ALIAS", POINTS_ALIAS },
            { "TIME_LAMPS", TIME_LAMPS }, { "TIME_ALIAS", TIME_ALIAS }, { "TIME_MANUAL", TIME_MANUAL },
            { "TIME_FULL", TIME_FULL }, { "TIME_SEASONAL", TIME_SEASONAL }, { "SPOIL_TIME_EXTRA", SPOIL_TIME_EXTRA },
            { "SPOIL_TIME_FOOD", SPOIL_TIME_FOOD }, { "SPOIL_LONGLIFE", SPOIL_LONGLIFE },
        }
        local checked, missing = 0, 0
        local kws = {}
        local generic = { seeds = true, cooked = true, hat = true, food = true, moist = true, carved = true, armor = true, mask = true }
        for _, e in ipairs(lists) do
            for k, v in pairs(e[2]) do
                local name = (type(k) == "string") and k or ((type(v) == "string") and v or nil)
                if name ~= nil then
                    checked = checked + 1
                    if P[name] == nil then
                        missing = missing + 1
                        if missing <= 120 then
                            WDC.ilog("[Item Status Display] cek nama: " .. e[1] .. " -> \"" .. name .. "\" TIDAK ADA di game")
                            -- Kata kunci untuk mencari nama asli: awalan (kata pertama), tiap kata lain yang bukan kata umum,
                            -- dan 5 huruf pertama untuk nama tanpa garis bawah.
                            local first = name:match("^([^_]+)")
                            if first ~= nil and #first >= 3 then
                                kws[#kws + 1] = { "awalan", first }
                            end
                            for tok in name:gmatch("[^_]+") do
                                if #tok >= 3 and not generic[tok] and tok ~= first then
                                    kws[#kws + 1] = { "mengandung", tok }
                                end
                            end
                            if first ~= nil and first == name and #name > 6 then
                                kws[#kws + 1] = { "mengandung", name:sub(1, 5) }
                            elseif first ~= nil and first == name and #name <= 6 then
                                kws[#kws + 1] = { "mengandung", name }
                            end
                        end
                    end
                end
            end
        end
        -- Nama prefab yang ada di game dan mirip dengan nama yang tidak ditemukan (tiap kata kunci sekali, maksimal 40 nama)
        local done = {}
        for _, kw in ipairs(kws) do
            local key = kw[1] .. ":" .. kw[2]
            if not done[key] then
                done[key] = true
                local found = {}
                for pname in pairs(P) do
                    if type(pname) == "string" then
                        local hit
                        if kw[1] == "awalan" then
                            hit = pname:sub(1, #kw[2]) == kw[2]
                        else
                            hit = pname:find(kw[2], 1, true) ~= nil
                        end
                        if hit then
                            found[#found + 1] = pname
                        end
                    end
                end
                table.sort(found)
                local shown = {}
                for i = 1, math.min(#found, 40) do
                    shown[i] = found[i]
                end
                WDC.ilog("[Item Status Display] cek nama: mirip (" .. kw[1] .. " \"" .. kw[2] .. "\", " .. #found .. " cocok): "
                    .. table.concat(shown, ", "))
            end
        end
        WDC.ilog("[Item Status Display] cek nama: selesai, " .. checked .. " nama dicek, " .. missing .. " tidak ditemukan (dari " .. total .. " prefab terdaftar)")
    end)
    if not ok then
        WDC.ilog("[Item Status Display] cek nama gagal: " .. tostring(err))
    end
end) end