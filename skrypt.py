#!/usr/bin/env python3
"""
Renames Polish public names (classes, enums, exported parameters, public methods,
signals, groups, referenced node names) to English across a Godot 4 project.

Usage (run from the project root, the folder with project.godot):
    python rename_to_english.py            # dry run: only reports what would change
    python rename_to_english.py --apply    # writes the changes

What it touches:
  *.gd              identifiers in code; string literals ONLY when the whole literal is a
                    mapped name (e.g. "wrog", &"szansa", "Cofanie"). Comments, other strings
                    and embedded shader blocks are never modified.
  *.tscn, *.tres    property keys, node names / parent paths, groups, signal connections,
                    NodePath("..."), script_class. Property VALUES (your dialogue texts) are
                    never modified.
It does NOT touch: res:// paths, file names, .uid files, project.godot, addons/, .godot/, .git/.
Private members (names starting with "_") are left as they are on purpose.
"""
import argparse
import re
import sys
from pathlib import Path

# --------------------------------------------------------------------------- mapping

CLASSES = {
    "Gracz": "Player", "Lowca": "Hunter", "Halas": "NoiseEmitter", "HalasGracza": "PlayerNoise",
    "Poczytalnosc": "Sanity", "CzarnyStwor": "BlackCreature", "OczyZjawa": "GhostEyes",
    "EkranSmierci": "DeathScreen", "EkranZdrowia": "HealthOverlay", "Niebo": "NightSky",
    "PowierzchniaKrokow": "FootstepSurface", "ChwytFizyki": "PhysicsGrabber",
    "RekaPrzedmiotow": "HeldItems", "PodgladPrzedmiotu": "ItemPreview",
    "InteraktywnyZawias": "InteractiveHinge", "ObiektDialogowy": "DialogObject",
    "MigotanieSwiatla": "FlickeringLight",
    # script preload constants
    "OczyScript": "EyesScript", "EkranSmierciScript": "DeathScreenScript",
    "PodgladScript": "PreviewScript",
    # enums and their values
    "Stan": "State", "Tryb": "FlickerMode", "Typ": "DoorKind", "Strona": "SpawnSide",
    "USPIONY": "DORMANT", "SLEDZENIE": "TRACKING", "POSCIG": "CHASE", "SZUKANIE": "SEARCH",
    "ATAK": "ATTACK", "ODPOCZYNEK": "REST", "OGLUSZONY": "STUNNED",
    "SPOKOJ": "CALM", "SERIA": "BURST", "CIEMNOSC": "DARKNESS",
    "LAGODNY": "MILD", "AWARIA": "FAILURE", "ZEPSUTA": "BROKEN",
    "ZAWIAS": "HINGE", "SZUFLADA": "DRAWER",
    "ZA_PLECAMI": "BEHIND", "LEWA": "LEFT", "PRAWA": "RIGHT", "LOSOWA_BOCZNA": "RANDOM_SIDE",
    # constants
    "ROZMIAR": "CAPACITY", "ROZMIAR_PASKA": "BAR_SIZE", "KLAWISZE_SLOTOW": "SLOT_KEYS",
}

# Node names that code looks up or that scenes contain
NODE_NAMES = {
    "Cofanie": "HandRetract", "Straszak": "Scare", "Chmury": "Clouds", "Ksiezyc": "Moon",
    "PoswiataKsiezyca": "MoonGlow", "SwiatloKsiezyca": "Moonlight", "BialeOczy": "WhiteEyes",
    "MuzykaMenu": "MenuMusic", "CzarnyStwor": "BlackCreature", "HalasGracza": "PlayerNoise",
    "Poczytalnosc": "Sanity",
}

# Groups (string literals and scene groups)
GROUPS = {
    "wrog": "enemy", "poczytalnosc": "sanity", "napis_dialogowy": "dialog_caption",
    "punkt_patrolu": "patrol_point", "reka_przedmiotow": "held_items",
    "intro_aktywne": "intro_active",
}

WORDS = {
    # --- Player
    "oczy_wlaczone": "eyes_enabled", "oczy_min_przerwa": "eyes_min_interval",
    "oczy_max_przerwa": "eyes_max_interval", "oczy_klawisz_testowy": "eyes_test_key",
    "sila_pchania": "push_force", "powierzchnie": "surfaces", "powierzchnia": "surface_index",
    "teren_prog_mieszania": "terrain_blend_threshold",
    "teren_tolerancja_wysokosci": "terrain_height_tolerance",
    "oczy": "eyes", "kontrola_zablokowana": "controls_locked", "kamera_zablokowana": "camera_locked",
    "moze_sterowac": "can_control", "schowaj_latarke": "stow_flashlight",
    # --- DeathScreen / HealthOverlay
    "scena_gry": "game_scene", "tekst_tytulu": "title_text", "tekst_przycisku": "button_text",
    "dzwiek": "sound", "dzwieki": "sounds", "glosnosc_db": "volume_db",
    "opoznienie_przycisku": "button_delay", "pokaz": "present",
    "plynnosc": "smoothing", "pulsowanie": "pulsing", "kolor_krwi": "blood_color",
    "szybkosc_czernienia": "blackout_speed", "rozmycie_wlaczone": "blur_enabled",
    "rozmycie_lod": "blur_lod", "rozmycie_start": "blur_start",
    "ustaw_natezenie": "set_intensity", "blysk_obrazen": "damage_flash", "smierc": "trigger_death",
    # --- Ambient music / spawner / main menu
    "muzyka": "music", "opoznienie_startu": "start_delay", "ustaw_glosnosc": "set_volume",
    "zatrzymaj": "stop_music",
    "scena_baterii": "battery_scene", "szansa": "chance", "maks_baterii": "max_batteries",
    "losowy_obrot": "random_rotation", "ukryj_markery": "hide_markers",
    "muzyka_glosnosc_db": "music_volume_db", "muzyka_fade_in": "music_fade_in",
    # --- NightSky
    "ksiezyc_wlaczony": "moon_enabled", "ksiezyc_azymut": "moon_azimuth",
    "ksiezyc_wysokosc": "moon_elevation", "ksiezyc_odleglosc": "moon_distance",
    "ksiezyc_rozmiar": "moon_size", "ksiezyc_kolor": "moon_color",
    "poswiata_rozmiar": "glow_size", "poswiata_kolor": "glow_color",
    "swiatlo_wlaczone": "moonlight_enabled", "swiatlo_kolor": "moonlight_color",
    "swiatlo_energia": "moonlight_energy", "swiatlo_cienie": "moonlight_shadows",
    "chmury_wlaczone": "clouds_enabled", "chmury_wysokosc": "clouds_height",
    "chmury_rozmiar_klocka": "cloud_block_size", "chmury_grubosc": "clouds_thickness",
    "chmury_promien": "clouds_radius", "chmury_prog": "clouds_threshold",
    "chmury_czestotliwosc": "clouds_frequency", "chmury_predkosc": "clouds_speed",
    "chmury_seed": "clouds_seed", "chmury_kolor": "clouds_color",
    "chmury_jasnosc": "clouds_brightness", "chmury_mgla_sila": "clouds_fog_strength",
    "chmury_mgla_mnoznik": "clouds_fog_multiplier", "chmury_mgla_gestosc": "clouds_fog_density",
    "chmury_mgla_kolor": "clouds_fog_color",
    # --- FootstepSurface
    "nazwa": "display_name", "id_tekstury": "texture_id", "grupa": "group_name",
    # --- pickups / item
    "daje_latarke": "gives_flashlight", "ilosc": "amount", "korzen_do_usuniecia": "root_to_remove",
    "ustaw_wyrzucony": "set_dropped", "bateria": "charge", "zapisana_bateria": "saved_charge",
    "opis": "description", "ikona": "icon", "stackowalny": "stackable", "uzywalny": "usable",
    "laduje_baterie": "battery_charge", "scena_swiata": "world_scene",
    "jest_latarka": "is_flashlight", "szablon": "template", "uzyj": "use_item", "wyrzuc": "drop_item",
    # --- inventory
    "zmieniono": "changed", "sloty": "slots", "przenies": "move_item", "ma_miejsce": "has_space",
    "dodaj": "add_item", "usun": "remove_from_slot", "usun_item": "remove_item", "indeks": "index",
    # --- flashlight
    "zabierz": "stow", "probuj_przeladowac": "try_reload", "moze_przeladowac": "can_reload",
    "jest_bateria": "is_battery", "_jest_bateria": "_is_battery",
    # --- held-object retraction
    "obiekt": "target_object", "swiatlo": "light", "maska_kolizji": "obstacle_mask",
    "dlugosc_obiektu": "object_length", "margines": "margin", "maks_cofniecie": "max_pullback",
    "pochylenie_stopnie": "tilt_degrees", "przyciemnianie_przy_scianie": "wall_dimming",
    # --- noise
    "zrob": "emit_noise", "uslysz": "hear_noise",
    "min_predkosc_ladowania": "min_landing_speed", "mnoznik_zasiegu": "range_multiplier",
    "min_zasieg": "min_range", "max_zasieg": "max_range", "mnoznik_kucania": "crouch_multiplier",
    "debug_halas": "debug_noise",
    # --- Sanity
    "wlaczona": "enabled", "wlaczony": "enabled", "wlaczone": "enabled",
    "maksimum": "maximum", "start_procent": "start_percent",
    "spadek_w_ciemnosci": "drain_in_darkness", "spadek_przy_oczach": "drain_near_eyes",
    "spadek_przy_wrogu": "drain_near_enemy", "regeneracja_w_swietle": "regen_in_light",
    "min_energia_lampy": "min_lamp_energy", "zasieg_lampy_mnoznik": "lamp_range_multiplier",
    "lampa_wymaga_widocznosci": "lamp_needs_line_of_sight", "maska_scian": "wall_mask",
    "obrazenia_przy_zerze": "damage_at_zero", "skutki_wlaczone": "effects_enabled",
    "oczy_mnoznik_przerwy": "eyes_interval_multiplier",
    "stwor_mnoznik_szansy": "creature_chance_multiplier",
    "lampy_mnoznik_przerwy": "lamps_interval_multiplier",
    "glitche_na_minute_max": "max_glitches_per_minute", "latarka_zuzycie_max": "flashlight_drain_max",
    "nakladka_wlaczona": "overlay_enabled", "szepty": "whispers",
    "szept_przerwa_max": "whisper_interval_max", "szept_przerwa_min": "whisper_interval_min",
    "szept_glosnosc_min_db": "whisper_volume_min_db", "szept_glosnosc_max_db": "whisper_volume_max_db",
    "dzwiek_serca": "heartbeat_sound", "serce_glosnosc_db": "heartbeat_volume_db",
    "wartosc": "value", "zmiana_na_s": "change_per_second", "wyczerpana": "depleted",
    "zmniejsz": "decrease", "zwieksz": "increase", "ustaw": "set_value", "szok": "shock",
    "poziom_strachu": "fear_level", "procent": "percent",
    # --- Hunter
    "aktywny": "active", "punkty_patrolu": "patrol_points", "model_obrot_y": "model_rotation_y",
    "maska_swiata": "world_mask", "sklonnosc_do_gracza": "player_bias",
    "predkosc_patrolu": "patrol_speed", "predkosc_sledzenia": "track_speed",
    "predkosc_poscigu": "chase_speed", "przyspieszenie": "acceleration",
    "predkosc_obrotu": "turn_speed", "czas_zaklinowania": "stuck_time",
    "zasieg_wzroku": "sight_range", "zasieg_z_latarka": "sight_range_with_flashlight",
    "kat_widzenia": "view_angle", "wysokosc_oczu": "eye_height", "czas_wykrycia": "detection_time",
    "zasieg_sprint": "hearing_sprint", "zasieg_chod": "hearing_walk",
    "zasieg_kucanie": "hearing_crouch", "tlumienie_scian": "wall_damping",
    "czas_zgubienia": "lose_time", "czas_szukania": "search_time", "zasieg_ataku": "attack_range",
    "opoznienie_ciosu": "hit_delay", "czas_ataku": "attack_time", "obrazenia": "damage",
    "odpoczynek_po_ataku": "rest_after_attack", "sanity_za_wykrycie": "sanity_loss_on_detection",
    "sanity_za_cios": "sanity_loss_on_hit", "oslepianie_latarka": "flashlight_stun",
    "czas_do_oglusz": "time_to_stun", "czas_ogluszenia": "stun_duration",
    "zasieg_oslepiania": "stun_range", "kat_oslepiania": "stun_angle",
    "teleport_gdy_daleko": "teleport_when_far", "dystans_teleportu": "teleport_distance",
    "czas_poza_kadrem": "time_off_screen", "anim_chod": "anim_walk", "anim_bieg": "anim_run",
    "anim_atak": "anim_attack", "dzwiek_ambient": "ambient_sound", "dzwieki_kroki": "footstep_sounds",
    "krok_dystans": "step_distance", "dzwiek_wykrycia": "detection_sound",
    "dzwiek_utraty": "lost_sound", "dzwiek_ataku": "attack_sound", "dzwiek_ogluszenia": "stun_sound",
    "max_dystans_dzwieku": "max_sound_distance", "tryb_testowy": "test_mode",
    "klawisz_testowy": "test_key", "debug_stan": "debug_state", "czujnosc": "alertness",
    "obudz": "wake_up", "uspij": "put_to_sleep", "wymus_poscig": "force_chase",
    "zagrozenie": "threat_level",
    # --- debug menu
    "klawisz": "toggle_key", "tylko_w_debug_buildzie": "debug_build_only",
    "hud_na_start": "hud_on_start", "szybkosc_noclip": "noclip_speed",
    # --- jumpscare
    "tylko_raz": "only_once", "opoznienie": "delay", "obraz": "image",
    "czas_pokazania": "display_time", "sila_wstrzasu": "shake_strength", "blysk": "flash",
    "szok_poczytalnosci": "sanity_shock",
    # --- BlackCreature
    "interwal_sprawdzania": "check_interval", "max_czas_zycia": "max_lifetime",
    "strona": "side", "kat_boczny": "side_angle", "max_kat": "max_angle", "odleglosc": "distance",
    "min_odleglosc": "min_distance", "wymagaj_linii_wzroku": "require_line_of_sight",
    "scena": "scene", "wysokosc": "height", "promien": "radius",
    "dzwiek_pojawienia": "spawn_sound", "dzwieki_znikniecia": "vanish_sounds",
    "glosnosc_znikniecia_db": "vanish_volume_db", "dzwiek_gdy_zniknie_sam": "vanish_sound_on_timeout",
    "znikniecie_w_glowie": "vanish_in_head", "sila_panoramy": "panning_strength",
    "czas_widocznosci": "visible_time",
    "znikaj_tylko_gdy_niezasloniety": "vanish_only_when_unobstructed",
    "debug_widzenie": "debug_vision", "wymus": "force_spawn",
    # --- GhostEyes
    "min_przerwa": "min_interval", "max_przerwa": "max_interval", "maks_oczu": "max_eyes",
    "max_kat_poziomy": "max_horizontal_angle", "min_kat_pionowy": "min_vertical_angle",
    "max_kat_pionowy": "max_vertical_angle", "min_odstep_miedzy_oczami": "min_eye_gap",
    "kat_patrzenia": "gaze_angle", "rozstaw": "eye_spacing", "czas_otwierania": "open_time",
    "czas_zanikania": "fade_time",
    # --- GlitchKamery
    "pierwsza_min": "first_min", "pierwsza_max": "first_max", "min_czas": "min_duration",
    "max_czas": "max_duration", "max_sila": "max_strength",
    # --- InteractiveHinge
    "typ": "kind", "os_lokalna": "local_axis", "kat_otwarcia": "open_angle",
    "przesuw_otwarcia": "open_travel", "dwustronne": "two_sided", "start_otwarcie": "start_open",
    "przycisk": "mouse_button", "maks_dystans": "max_distance", "maks_odchylenie": "max_deviation",
    "sledzenie": "follow", "maks_krok_kat": "max_angle_step", "maks_krok_przesuw": "max_travel_step",
    "tlumienie": "damping", "odbicie": "bounce", "zatrzask": "latch", "zablokowane": "locked",
    "klucz": "key_item", "zuzyj_klucz": "consume_key", "prompt_otworz": "prompt_open",
    "prompt_zamknij": "prompt_close", "prompt_zablokowane": "prompt_locked",
    "dzwiek_otwarcie": "open_sound", "dzwiek_zamkniecie": "close_sound",
    "dzwiek_skrzyp": "creak_sound", "dzwiek_zamkniete": "locked_sound",
    "dzwiek_odblokowanie": "unlock_sound", "halas_wlaczony": "noise_enabled",
    "halas_zasieg_max": "noise_range_max", "halas_prog": "noise_threshold",
    "popchnij": "push_open", "odblokuj_na_sile": "force_unlock",
    # --- held items
    "nazwa_przedmiotu": "item_name", "zawsze_dostepny": "always_available", "odstep": "use_interval",
    "animacja": "animation", "blysk_czas": "flash_time", "czy_dostepny": "is_available",
    "mozna_schowac": "can_stow", "uzyj_glowny": "use_primary", "uzyto": "used",
    "gracz": "player", "auto_przypisz_nowe": "auto_assign_new", "czas_zmiany": "switch_time",
    "opuszczenie": "lower_distance", "kolko_myszy": "mouse_wheel", "klawisz_chowania": "stow_key",
    "klawisz_wyrzutu": "drop_key", "pokaz_nazwe": "show_name", "pasek_widoczny": "bar_visible",
    "pasek_tylko_w_ekwipunku": "bar_only_in_inventory", "zmieniono_przedmiot": "held_item_changed",
    "wyposaz_obsluge": "equip_handler",
    # --- grabber
    "min_dystans": "min_distance", "max_dystans": "max_distance", "max_masa": "max_mass",
    "max_predkosc": "max_speed", "sila_rzutu": "throw_strength", "maks_oddalenie": "max_separation",
    # --- camera shadow model
    "odsuniecie_kamery": "camera_offset_back", "podniesienie_kamery": "camera_offset_up",
    # --- inventory UI / preview
    "otwarty": "is_open", "otworz": "open_panel", "zamknij": "close_panel", "zamknieto": "closed",
    # --- dialog object
    "tekst": "text", "czas_wyswietlania": "display_time", "efekt_pisania": "typing_effect",
    "czytaj_na_glos": "read_aloud", "debug_czas": "debug_timing",
    # --- Intro
    "nazwa_postaci": "character_name", "podtytul": "subtitle", "rozmiar_tytulu": "title_size",
    "rozmiar_tekstu": "text_size", "rozmiar_podpowiedzi": "hint_size",
    "kolor_tytulu": "title_color", "kolor_tekstu": "text_color", "kolor_tla": "background_color",
    "czas_wejscia": "fade_in_time", "czas_pojawiania_linii": "line_fade_time",
    "odstep_miedzy_liniami": "line_interval", "czas_czytania_na_znak": "read_time_per_char",
    "min_czas_czytania": "min_read_time", "czas_znikania_strony": "page_fade_out_time",
    "przerwa_miedzy_stronami": "page_gap", "czas_zakonczenia": "ending_fade_time",
    "czas_skipu": "skip_fade_time", "strony_obrazkowe": "page_images",
    "wysokosc_obrazka": "image_height", "pauzuj_gre": "pause_game",
    "pokazuj_przy_kazdym_starcie": "show_on_every_start",
    # --- pause menu
    "tytul": "title", "rozmiar_czcionki": "font_size", "dzwiek_klik": "click_sound",
    "glosnosc_klik_db": "click_volume_db", "pauzuj": "open_pause_menu", "wznow": "resume_game",
    # --- FlickeringLight
    "drzenie": "jitter", "spokoj_min": "calm_min", "spokoj_max": "calm_max",
    "seria_min": "burst_min", "seria_max": "burst_max", "krok_min": "step_min", "krok_max": "step_max",
    "szansa_zgaszenia": "blackout_chance", "min_jasnosc": "min_brightness",
    "szansa_ciemnosci": "darkness_chance", "ciemnosc_min": "darkness_min",
    "ciemnosc_max": "darkness_max", "rozblysk_po_ciemnosci": "flash_after_darkness",
    "mesh_zarowki": "bulb_mesh", "emisja_bazowa": "base_emission",
    "dzwiek_bzyczenia": "buzz_sound", "bzyczenie_db": "buzz_volume_db",
    "dzwiek_klik": "click_sound", "klik_db": "click_volume_db", "tryb": "mode",
    "wymus_serie": "force_burst", "wylacz_na": "turn_off_for", "wylacz": "turn_off", "wlacz": "turn_on",
    # --- audio helper
    "zapetl": "enable_loop",
}

# Generic words renamed only as method calls / declarations (".name(" and "func name(")
METHODS = {"ma": "has_item", "ile": "count_of"}

# Per-file overrides (.gd only). Used where one Polish word has a different meaning per file.
OVERRIDES = {
    "character_body_3d.gd": {"powierzchnia": "surface"},
    "flashlight.gd": {"bateria": "found_battery"},
    "oczy_zjawa.gd": {"kolor": "color", "rozmiar": "eye_size"},
    "chwytfizyka.gd": {
        "sila": "grab_strength", "zasieg": "reach", "maska": "obstacle_mask",
        "przycisk": "grab_button",
    },
    "reka_przedmiot.gd": {"odstep": "spacer"},
    "podglad_przedmiot.gd": {"odstep": "spacer"},
    "Intro.gd": {"odstep": "spacer"},
    "inventory_ui.gd": {"odstep": "gap"},
}

# --------------------------------------------------------------------------- engine

GLOBAL_TABLE = {**WORDS, **CLASSES, **NODE_NAMES, **GROUPS}
IDENT_RE = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
METHOD_RE = re.compile(r"(?:(?<=\.)|(?<=func ))(" + "|".join(map(re.escape, METHODS)) + r")(?=\()")
SKIP_DIRS = {".git", ".godot", "addons", ".import"}


def split_gdscript(text):
    """Yields (kind, chunk); kind is code | comment | string | triple."""
    i, n, start = 0, len(text), 0
    while i < n:
        c = text[i]
        if c == "#":
            if i > start:
                yield "code", text[start:i]
            j = text.find("\n", i)
            j = n if j == -1 else j
            yield "comment", text[i:j]
            i = start = j
        elif text.startswith('"""', i) or text.startswith("'''", i):
            if i > start:
                yield "code", text[start:i]
            q = text[i:i + 3]
            j = text.find(q, i + 3)
            j = n if j == -1 else j + 3
            yield "triple", text[i:j]
            i = start = j
        elif c in "\"'":
            if i > start:
                yield "code", text[start:i]
            j = i + 1
            while j < n and text[j] != c and text[j] != "\n":
                j += 2 if text[j] == "\\" else 1
            j = min(j + 1, n)
            yield "string", text[i:j]
            i = start = j
        else:
            i += 1
    if start < n:
        yield "code", text[start:]


# Single plain words that are used as string keys in code (get("aktywny"), {"ilosc": ...}).
# Other single words (e.g. "klucz", "tekst") are real Polish words and could be game text,
# so a string literal is only renamed if it is snake_case, CamelCase or listed here.
STRING_SINGLE_WORDS = {
    "szansa", "ilosc", "nazwa", "ikona", "aktywny", "oczy", "wlaczony", "wlaczona",
    "uslysz", "zagrozenie", "wrog", "poczytalnosc",
}


def _is_name_literal(inner):
    return "_" in inner or inner[:1].isupper() or inner in STRING_SINGLE_WORDS


def transform_gd(text, table, used):
    def sub_ident(m):
        new = table.get(m.group(0))
        if new is None:
            return m.group(0)
        used[m.group(0)] = new
        return new

    def sub_method(m):
        used[m.group(1)] = METHODS[m.group(1)]
        return METHODS[m.group(1)]

    out = []
    for kind, chunk in split_gdscript(text):
        if kind == "code":
            chunk = IDENT_RE.sub(sub_ident, chunk)
            chunk = METHOD_RE.sub(sub_method, chunk)
        elif kind == "string" and len(chunk) >= 2 and chunk[-1] == chunk[0]:
            inner = chunk[1:-1]
            if inner in table and _is_name_literal(inner):
                used[inner] = table[inner]
                chunk = chunk[0] + table[inner] + chunk[-1]
        out.append(chunk)
    return "".join(out)


def collisions(original, used):
    code = "".join(c for k, c in split_gdscript(original) if k == "code")
    found = []
    for old, new in used.items():
        decl = re.search(r"\b(?:var|const|func|signal)\s+" + re.escape(new) + r"\b", code)
        param = re.search(r"[(,]\s*" + re.escape(new) + r"\s*[:,)=]", code)
        if decl or param:
            found.append((old, new))
    return found


NAME_ATTR = re.compile(r'(\bname=")([^"]*)(")')
PARENT_ATTR = re.compile(r'(\b(?:parent|from|to)=")([^"]*)(")')
GROUPS_ATTR = re.compile(r'(\bgroups=\[)([^\]]*)(\])')
SIGNAL_ATTR = re.compile(r'(\b(?:signal|method)=")([^"]*)(")')
SCRIPT_CLASS_ATTR = re.compile(r'(\bscript_class=")([^"]*)(")')
NODEPATH = re.compile(r'(NodePath\(")([^"]*)("\))')
PROP_KEY = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)(\s*=\s*)(.*)$", re.S)
QUOTED_ONLY = re.compile(r'^"([^"]*)"(\s*)$', re.S)


def _segments(path, table):
    return "/".join(table.get(s, s) for s in path.split("/"))


def transform_scene(text, used):
    out = []
    for line in text.splitlines(keepends=True):
        s = line.lstrip()
        if s.startswith("["):
            def rep(regex, fn):
                nonlocal line
                line = regex.sub(fn, line)
            rep(NAME_ATTR, lambda m: m.group(1) + _track(NODE_NAMES, m.group(2), used) + m.group(3))
            rep(PARENT_ATTR, lambda m: m.group(1) + _segments_tracked(m.group(2), used) + m.group(3))
            rep(GROUPS_ATTR, lambda m: m.group(1) + re.sub(
                r'"([^"]*)"', lambda g: '"' + _track(GROUPS, g.group(1), used) + '"', m.group(2)) + m.group(3))
            rep(SIGNAL_ATTR, lambda m: m.group(1) + _track(WORDS, m.group(2), used) + m.group(3))
            rep(SCRIPT_CLASS_ATTR, lambda m: m.group(1) + _track(CLASSES, m.group(2), used) + m.group(3))
        else:
            m = PROP_KEY.match(line)
            if m:
                key, value = m.group(2), m.group(4)
                new_key = _track(WORDS, key, used)
                q = QUOTED_ONLY.match(value)
                if q:   # string value that is exactly a node/group name, e.g. held_root_name = "Cofanie"
                    inner = q.group(1)
                    repl = NODE_NAMES.get(inner) or GROUPS.get(inner)
                    if repl:
                        used[inner] = repl
                        value = '"' + repl + '"' + q.group(2)
                line = m.group(1) + new_key + m.group(3) + value
        line = NODEPATH.sub(lambda m: m.group(1) + _segments_tracked(m.group(2), used) + m.group(3), line)
        out.append(line)
    return "".join(out)


def _track(table, key, used):
    new = table.get(key)
    if new is None:
        return key
    used[key] = new
    return new


def _segments_tracked(path, used):
    head, sep, prop = path.partition(":")
    return "/".join(_track(NODE_NAMES, s, used) for s in head.split("/")) + sep + prop


def iter_files(root):
    for p in sorted(root.rglob("*")):
        if not p.is_file() or p.suffix not in {".gd", ".tscn", ".tres"}:
            continue
        if SKIP_DIRS.intersection(p.relative_to(root).parts):
            continue
        yield p


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", default=".", help="project root (folder with project.godot)")
    ap.add_argument("--apply", action="store_true", help="write changes (default is a dry run)")
    args = ap.parse_args()

    root = Path(args.root).resolve()
    if not (root / "project.godot").exists():
        sys.exit(f"No project.godot in {root}. Run from the project root or pass --root.")

    changed_files, total = 0, 0
    warnings = []
    for path in iter_files(root):
        raw = path.read_bytes()
        try:
            original = raw.decode("utf-8")
        except UnicodeDecodeError:
            print(f"SKIP (not UTF-8): {path.relative_to(root)}")
            continue
        used = {}
        if path.suffix == ".gd":
            table = {**GLOBAL_TABLE, **OVERRIDES.get(path.name, {})}
            result = transform_gd(original, table, used)
            for old, new in collisions(original, used):
                warnings.append(f"{path.relative_to(root)}: '{old}' -> '{new}' (name '{new}' already declared here)")
        else:
            result = transform_scene(original, used)
        if result != original:
            changed_files += 1
            total += len(used)
            print(f"{'WRITE' if args.apply else 'would change'}: {path.relative_to(root)} ({len(used)} distinct names)")
            if args.apply:
                path.write_bytes(result.encode("utf-8"))

    print(f"\n{changed_files} files, {total} name replacements{'' if args.apply else ' (dry run, nothing written)'}")
    if warnings:
        print("\nPossible name collisions, check these by hand:")
        for w in warnings:
            print("  " + w)


if __name__ == "__main__":
    main()