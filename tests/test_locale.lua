local Expect = require("expect")
local FakeGame = require("fake_game")
local FakeAlerts = require("fake_alerts")
local Geometry = require("encosted.domain.geometry")

local Tests = {}

local SETTINGS_FILE = TEST_ROOT .. "/src/EncostedMenu/settings.txt"

local function locale()
    package.loaded["encosted.ui.locale"] = nil
    local Locale = require("encosted.ui.locale")
    Locale.use("pt")
    return Locale
end

function Tests.single_texts_and_texts_built_from_pieces_are_translated()
    local Locale = locale()
    Expect.equal(Locale.text("Breeding"), "Criação")
    Expect.equal(Locale.text("Heading to Small Settlement"), "Indo para Small Settlement")
    Expect.equal(Locale.text("Heading to the fast travel at Bridge"), "Indo para a viagem rápida em Bridge")
    Expect.equal(Locale.text("Weak to Fire, Water"), "Fraco contra Fogo, Água")
    Expect.equal(Locale.text("Fire / Dark"), "Fogo / Trevas")
    Expect.equal(Locale.text("Lucky Lamball  42 m NW"), "Lamball Sortudo  42 m NO")
    Expect.equal(Locale.text("Hungry, Sick - Base 1"), "Com fome, Doente - Base 1")
    Expect.equal(Locale.text("BEST PICK - SLOT 2"), "MELHOR ESCOLHA - ESPAÇO 2")
    Expect.equal(Locale.text("Pal Merchant - Small Settlement"), "Mercador de Pals - Small Settlement")
    Expect.equal(
        Locale.text("Foxparks (male, Lv 12, Palbox page 1) + Pengullet (female, Lv 9, with you)"),
        "Foxparks (macho, Nv 12, Palbox página 1) + Pengullet (fêmea, Nv 9, com você)"
    )
    Expect.equal(Locale.text("Farmhouse: empty, no Cake"), "Farmhouse: vazio, sem Bolo")
    Expect.equal(Locale.text("Breed Foxparks Cryst"), "Criar Foxparks Cryst")
    Expect.equal(Locale.text("157 m  NW      2:30"), "157 m  NO      2:30")
    Expect.equal(Locale.text("Whole game (295)"), "Todos do jogo (295)")
    Expect.equal(Locale.text("Can make (180)"), "Posso criar (180)")
    Expect.equal(Locale.text("NEED"), "FALTA")
    Expect.equal(
        Locale.text("Parents: Lamball (male) + Cattiva (female). You need: a male Lamball, Cattiva"),
        "Pais: Lamball (macho) + Cattiva (fêmea). Falta: Lamball macho, Cattiva"
    )
    Expect.equal(Locale.text("You need: a female Anubis"), "Falta: Anubis fêmea")
end

function Tests.names_and_unknown_text_are_drawn_as_they_are()
    local Locale = locale()
    Expect.equal(Locale.text("Lamball"), "Lamball")
    Expect.equal(Locale.text("Farmhouse"), "Farmhouse")
    Expect.equal(Locale.text("12:30"), "12:30")
    Expect.equal(Locale.text(""), "")
    Expect.equal(Locale.text(nil), nil)
    Locale.use("en")
    Expect.equal(Locale.text("Breeding"), "Breeding")
end

function Tests.wrapped_lines_keep_every_accent()
    local Locale = locale()
    local Text = require("encosted.ui.text")
    local canvas = {
        tr = function(_, text) return Locale.text(text) end,
        text_width = function(_, text) return #text * 8.0 end,
    }
    local lines = Text.wrap(canvas, "How far around you it looks", 200.0, 1.0)
    Expect.equal(table.concat(lines, " "), "Até que distância à sua volta ele procura")
end

function Tests.capitals_keep_their_accents()
    local Locale = locale()
    Expect.equal(Locale.upper("criação rápida"), "CRIAÇÃO RÁPIDA")
end

-- English words that never belong in a Portuguese screen. A text that still has one was
-- missed by the dictionary.
local ENGLISH = { " the ", " your ", "Your ", " and ", " you ", " with ", "Not ", " not ", " is ", "Start", "Stop ", " to ", " of " }

local function english_left(world)
    local found = {}
    for _, text in ipairs(world.texts) do
        local padded = " " .. text .. " "
        for _, word in ipairs(ENGLISH) do
            if padded:find(word, 1, true) then
                found[#found + 1] = text
                break
            end
        end
    end
    return found
end

function Tests.in_game_every_page_of_the_menu_is_in_portuguese()
    local x, y = Geometry.map_to_world(75.0, -440.0)
    local options = {
        x = x, y = y,
        files = { [SETTINGS_FILE] = "ui.language=pt\nbattle.card=false\n" },
        camps = { { name = "Farm", workers = { { id = "SheepBall" } } } },
        incubators = {},
        breeding = { box = { { id = "Kitsunebi", gender = 1 }, { id = "Penguin", gender = 2 } }, cakes = 1 },
    }
    local world = FakeGame.install(options)
    FakeAlerts.install(world, options)
    FakeGame.load_mod(TEST_ROOT)
    world.run(2)
    world.press("INS")
    local missed, pages = {}, {}
    for _ = 1, 9 do
        world.run(3)
        for _ = 1, 20 do
            world.press("DOWN_ARROW")
            world.frame()
            for _, text in ipairs(english_left(world)) do
                missed[text] = true
            end
        end
        pages[#pages + 1] = world.texts[1]
        world.press("PAGE_DOWN")
    end
    local list = {}
    for text in pairs(missed) do
        list[#list + 1] = text
    end
    table.sort(list)
    Expect.equal(table.concat(list, " | "), "", "English left on the menu")
    Expect.truthy(world.shows("Opções") or world.shows("Piloto"))
end

function Tests.in_game_the_language_can_be_switched_back_to_english()
    local x, y = Geometry.map_to_world(75.0, -440.0)
    local world = FakeGame.install({ x = x, y = y, files = { [SETTINGS_FILE] = "ui.language=pt\nbattle.card=false\n" } })
    FakeGame.load_mod(TEST_ROOT)
    world.frame()
    world.press("INS")
    world.frame()
    Expect.truthy(world.shows("Ligar o piloto"))
    for _ = 1, 7 do
        world.press("PAGE_DOWN")
    end
    world.frame()
    Expect.truthy(world.shows("Idioma"))
    world.press("DOWN_ARROW")
    world.press("DOWN_ARROW")
    world.press("RIGHT_ARROW")
    world.frame()
    Expect.truthy(world.shows("Language"))
    Expect.truthy(world.shows("English"))
    Expect.truthy(world.saved():find("ui.language=en", 1, true) ~= nil)
end

return Tests
