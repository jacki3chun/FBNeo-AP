"""The tracker beside the client's log: buttons, super, characters and arcade progress, lit up as they're found.
Shared by every game: everything comes from the game's ids module (ctx.ids). Drawn with Kivy shapes only.
Adapted from the 3SX-AP item grid.
"""

from collections import Counter
from typing import Any

# Arcade button colors, by strength (light, medium, heavy)
STRENGTH_COLORS = [(0.25, 0.65, 1.0, 1), (1.0, 0.8, 0.15, 1), (0.95, 0.25, 0.25, 1)]
LIT = (0.85, 0.45, 0.1, 1)  # items found
DONE = (0.2, 0.7, 0.3, 1)  # checks done
OFF = (0.22, 0.22, 0.25, 1)
OFF_TEXT = (0.55, 0.55, 0.6, 1)
LIT_TEXT = (1, 1, 1, 1)
SELECTED = (0.3, 0.95, 0.4, 1)  # outline: the character shown (per_character) or cleared (free_pick)
NO_OUTLINE = (0, 0, 0, 0)


def make_gui(base_class: type) -> type:
    """Wraps Archipelago's client window class with the tracker."""
    from kivy.graphics import Color, Ellipse, Line, RoundedRectangle
    from kivy.metrics import dp
    from kivy.uix.behaviors import ButtonBehavior
    from kivy.uix.label import Label
    from kivymd.uix.boxlayout import MDBoxLayout
    from kivymd.uix.gridlayout import MDGridLayout
    from kivymd.uix.label import MDLabel
    from kivymd.uix.scrollview import MDScrollView

    class Tile(ButtonBehavior, Label):
        """A rounded tile (or a round arcade button) with a label, lit or not, optionally outlined."""

        def __init__(self, text: str, round_shape: bool = False, lit_color=LIT, size_dp=(0, 26), **kwargs):
            super().__init__(text=text, font_size=dp(11), halign="center", valign="middle", shorten=True,
                             shorten_from="right", **kwargs)
            self.round_shape = round_shape
            self.lit_color = lit_color
            self.size_hint_y = None
            self.height = dp(size_dp[1])

            if size_dp[0]:
                self.size_hint_x = None
                self.width = dp(size_dp[0])

            with self.canvas.before:
                self._fill = Color(*OFF)
                self._shape = Ellipse() if round_shape else RoundedRectangle(radius=[dp(5)])
                self._border_color = Color(*NO_OUTLINE)
                self._border = Line(width=dp(1.4))

            self.bind(pos=self._redraw, size=self._redraw)
            self.set_state(False)

        def _redraw(self, *_args) -> None:
            self.text_size = self.size

            if self.round_shape:
                d = min(self.width, self.height)
                x = self.x + (self.width - d) / 2
                y = self.y + (self.height - d) / 2
                self._shape.pos, self._shape.size = (x, y), (d, d)
                self._border.ellipse = (x, y, d, d)
            else:
                self._shape.pos, self._shape.size = self.pos, self.size
                self._border.rounded_rectangle = (self.x, self.y, self.width, self.height, dp(5))

        def set_state(self, lit: bool, outline: bool = False, color=None) -> None:
            self._fill.rgba = (color or self.lit_color) if lit else OFF
            self.color = LIT_TEXT if lit else OFF_TEXT
            self._border_color.rgba = SELECTED if outline else NO_OUTLINE

    def section(title: str) -> MDLabel:
        return MDLabel(text=title, role="small", bold=True, size_hint_y=None, height=dp(20), adaptive_height=False)

    def tile_row(cols: int, spacing: float = 4) -> MDGridLayout:
        return MDGridLayout(cols=cols, spacing=dp(spacing), size_hint_y=None, adaptive_height=True)

    class FBNeoManager(base_class):
        selected_character: int | None = None

        def build(self):
            self.base_title = f"{self.ctx.ids.GAME} Client"
            container = super().build()
            self.item_panel = MDBoxLayout(orientation="vertical", size_hint_y=None, adaptive_height=True,
                                          spacing=dp(4), padding=(dp(8), dp(6)))
            scroll = MDScrollView(size_hint_x=None, width=dp(250))
            scroll.add_widget(self.item_panel)
            self.main_area_container.add_widget(scroll)
            self.build_item_panel()
            return container

        # ---- Layout ----

        def build_item_panel(self) -> None:
            """(Re)builds the tiles: which ones exist depends on the seed's options."""
            ids = self.ctx.ids
            panel = self.item_panel
            panel.clear_widgets()
            data: dict[str, Any] = self.ctx.slot_data or {}
            self.per_character = data.get("character_mode") == "per_character"
            self.characters: list[int] = list(data.get("characters") or [])
            self.character_tiles: dict[int, Tile] = {}

            launch = Tile("Launch game", lit_color=DONE, size_dp=(0, 30))
            launch.set_state(True)
            launch.bind(on_release=lambda _t: self.ctx.launch_game())
            panel.add_widget(launch)

            if not data:
                panel.add_widget(MDLabel(text="Connect to a room to see your items.", role="small",
                                         adaptive_height=True))
                return

            if self.per_character and self.selected_character not in self.characters:
                owned = self.ctx.owned()
                playable = [c for c in self.characters if ids.character_item(c) in owned]
                self.selected_character = (playable or self.characters or [None])[0]

            panel.add_widget(section("Buttons"))
            grid = tile_row(6, 4)
            self.button_tiles = []

            for i, name in enumerate(ids.BUTTONS):
                tile = Tile(ids.BUTTON_CODES[name], round_shape=True, lit_color=STRENGTH_COLORS[i % 3],
                            size_dp=(0, 30))
                self.button_tiles.append(tile)
                grid.add_widget(tile)

            panel.add_widget(grid)

            self.super_title = section(ids.SUPER_ITEM)
            panel.add_widget(self.super_title)
            self.super_tile = Tile(ids.SUPER_ITEM)
            panel.add_widget(self.super_tile)

            panel.add_widget(section("Characters" + (" (tap one to show it)" if self.per_character else "")))
            grid = tile_row(3)

            for cid in self.characters:
                tile = Tile(ids.CHARACTERS[cid], size_dp=(0, 24))

                if self.per_character:
                    tile.bind(on_release=lambda _t, c=cid: self.select_character(c))

                self.character_tiles[cid] = tile
                grid.add_widget(tile)

            panel.add_widget(grid)

            self.arcade_title = section("Arcade")
            panel.add_widget(self.arcade_title)
            grid = tile_row(5)
            self.fight_tiles = [Tile(str(n)) for n in range(1, ids.ARCADE_FIGHTS + 1)]
            self.clear_tile = Tile("Clear")

            for tile in self.fight_tiles + [self.clear_tile]:
                grid.add_widget(tile)

            panel.add_widget(grid)
            self.goal_label = MDLabel(text="", role="small", adaptive_height=True)
            panel.add_widget(self.goal_label)
            self.update_item_panel()

        def select_character(self, cid: int) -> None:
            self.selected_character = cid
            self.build_item_panel()

        # ---- State ----

        def update_item_panel(self) -> None:
            ctx = self.ctx
            ids = ctx.ids
            data: dict[str, Any] = ctx.slot_data or {}

            if not data or not hasattr(self, "button_tiles"):
                return

            names = Counter(ctx.item_names.lookup_in_game(item.item) for item in ctx.items_received)
            checked = ctx.checked_locations or set()

            def owned(name: str) -> bool:
                return names.get(name, 0) > 0

            def done(name: str) -> bool:
                return ids.LOCATION_TABLE.get(name) in checked

            lock_buttons = data.get("lock_buttons", 1)

            for name, tile in zip(ids.BUTTONS, self.button_tiles):
                tile.set_state(not lock_buttons or owned(name))

            cid = self.selected_character if self.per_character else None
            super_name = ids.SUPER_ITEM if cid is None else ids.super_item(cid)
            self.super_tile.text = super_name
            self.super_tile.set_state(not data.get("lock_super", 1) or owned(super_name))

            cleared_chars = getattr(ctx, "cleared_chars", set())  # real clears reported by the game

            for c, tile in self.character_tiles.items():
                cleared = c in cleared_chars
                unlocked = not data.get("lock_characters", 1) or owned(ids.character_item(c))
                # outline: the character shown (per_character), or cleared (free_pick)
                tile.set_state(unlocked, outline=(c == cid) if self.per_character else cleared)

            for n, tile in enumerate(self.fight_tiles, start=1):
                name = ids.char_fight_location(cid, n) if cid is not None else ids.fight_location(n)
                tile.set_state(done(name), color=DONE)

            if cid is not None:
                self.arcade_title.text = f"Arcade ({ids.CHARACTERS[cid]})"
                self.clear_tile.set_state(done(ids.char_clear_location(cid)), color=DONE)
            else:
                clears = len(cleared_chars & set(self.characters))
                self.arcade_title.text = "Arcade"
                self.clear_tile.text = f"Clears {clears}"
                self.clear_tile.set_state(clears > 0, color=DONE)

            total = len(ctx.server_locations or ())
            text = f"Checks: {len(checked)}/{total}" if total else ""

            try:
                text += "\n" + ctx.goal_text()
            except Exception:  # never let the panel break the client
                pass

            self.goal_label.text = text

    return FBNeoManager
