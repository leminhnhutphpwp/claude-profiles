"""GTK 3 window (SPEC §1-3). Python + PyGObject, both preinstalled on Linux Mint."""
import math
import os
import subprocess
import threading

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Gdk, Gio, GLib, Gtk, Pango, PangoCairo  # noqa: E402

from . import core, processes  # noqa: E402

APP_ID = "io.github.leminhnhutphpwp.ClaudeProfiles"
ACCENT = "#d97757"
ACC_HUES = ["#3b82f6", "#8b5cf6", "#14b8a6", "#ec4899", "#6366f1", "#22c55e", "#34d399", "#06b6d4"]
HERE = os.path.dirname(os.path.realpath(__file__))
ICON = os.path.join(HERE, "..", "icons", "claude-profiles-256.png")
DEFAULT_SIZE = (920, 560)

CSS = f"""
.accent-row:selected, treeview.view:selected, treeview.view:selected:focus {{
  background-color: {ACCENT}; color: #ffffff;
}}
button.suggested-action {{
  background-image: none; background-color: {ACCENT}; border-color: shade({ACCENT}, 0.85); color: #ffffff;
}}
button.suggested-action:hover {{ background-color: shade({ACCENT}, 1.08); }}
button.suggested-action:disabled {{ background-color: alpha({ACCENT}, 0.45); color: alpha(#ffffff, 0.8); }}
.pill {{
  border-radius: 999px; padding: 1px 9px; font-size: smaller;
  background-color: alpha(currentColor, 0.08); color: alpha(currentColor, 0.75);
}}
.pill.missing {{ background-color: {ACCENT}; color: #ffffff; }}
.pill.warning {{ background-color: alpha({ACCENT}, 0.18); }}
.sidebar-sub {{ font-size: smaller; opacity: 0.65; }}
.empty-title {{ font-size: larger; }}
.empty-detail, .status {{ opacity: 0.65; }}
"""

def tnum_attrs():
    attrs = Pango.AttrList()
    attrs.insert(Pango.attr_font_features_new("tnum 1"))
    return attrs


def hex_rgb(color):
    color = color.lstrip("#")
    return tuple(int(color[i:i + 2], 16) / 255 for i in (0, 2, 4))


# ---------------------------------------------------------------- small widgets

class Avatar(Gtk.DrawingArea):
    """Round 26 px avatar: main = orange + white four-point star, accN = fixed hue + number."""

    def __init__(self, profile):
        super().__init__()
        self.profile = profile
        self.set_size_request(26, 26)
        self.set_valign(Gtk.Align.CENTER)
        self.connect("draw", self.on_draw)

    def on_draw(self, _widget, cr):
        p = self.profile
        color = ACCENT if p.is_main else ACC_HUES[(p.number - 1) % len(ACC_HUES)]
        cr.set_source_rgb(*hex_rgb(color))
        cr.arc(13, 13, 13, 0, 2 * math.pi)
        cr.fill()
        cr.set_source_rgb(1, 1, 1)
        if p.is_main:
            outer, inner = 8.0, 2.2
            for i in range(8):
                r = outer if i % 2 == 0 else inner
                a = -math.pi / 2 + i * math.pi / 4
                (cr.move_to if i == 0 else cr.line_to)(13 + r * math.cos(a), 13 + r * math.sin(a))
            cr.close_path()
            cr.fill()
        else:
            layout = self.create_pango_layout(str(p.number))
            layout.set_font_description(Pango.FontDescription("Sans Bold 10"))
            w, h = layout.get_pixel_size()
            cr.move_to(13 - w / 2, 13 - h / 2)
            PangoCairo.show_layout(cr, layout)
        return False


class RunningDot(Gtk.DrawingArea):
    """7 px green dot with a soft halo when running; grey at 35 % when stopped."""

    def __init__(self):
        super().__init__()
        self.running = False
        self.set_size_request(15, 15)
        self.set_valign(Gtk.Align.CENTER)
        self.connect("draw", self.on_draw)

    def set_running(self, running):
        if running != self.running:
            self.running = running
            self.queue_draw()
        self.set_tooltip_text("Đang chạy" if running else "Đang tắt")

    def on_draw(self, _widget, cr):
        if self.running:
            cr.set_source_rgba(0.2, 0.75, 0.35, 0.25)
            cr.arc(7.5, 7.5, 7, 0, 2 * math.pi)
            cr.fill()
            cr.set_source_rgb(0.2, 0.75, 0.35)
        else:
            cr.set_source_rgba(0.5, 0.5, 0.5, 0.35)
        cr.arc(7.5, 7.5, 3.5, 0, 2 * math.pi)
        cr.fill()
        return False


class ProfileRow(Gtk.ListBoxRow):
    def __init__(self, profile):
        super().__init__()
        self.profile = profile
        self.get_style_context().add_class("accent-row")
        box = Gtk.Box(spacing=9, margin_start=8, margin_end=8, margin_top=5, margin_bottom=5)
        box.pack_start(Avatar(profile), False, False, 0)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.title = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.END)
        self.sub = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.END)
        self.sub.get_style_context().add_class("sidebar-sub")
        texts.pack_start(self.title, False, False, 0)
        texts.pack_start(self.sub, False, False, 0)
        box.pack_start(texts, True, True, 0)
        self.dot = RunningDot()
        box.pack_end(self.dot, False, False, 0)
        self.add(box)

    def update(self, nickname, account, running):
        self.title.set_markup(f"<b>{GLib.markup_escape_text(nickname or self.profile.label)}</b>")
        self.sub.set_text(self.profile.label if nickname else (account[:8] if account else "chưa đăng nhập"))
        self.dot.set_running(running)


def empty_state(icon, title, detail=None):
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, valign=Gtk.Align.CENTER, halign=Gtk.Align.CENTER)
    image = Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.DIALOG)
    image.set_opacity(0.45)
    box.pack_start(image, False, False, 0)
    label = Gtk.Label(label=title)
    label.get_style_context().add_class("empty-title")
    box.pack_start(label, False, False, 0)
    detail_label = Gtk.Label(label=detail or "", wrap=True, justify=Gtk.Justification.CENTER, max_width_chars=50)
    detail_label.get_style_context().add_class("empty-detail")
    detail_label.set_no_show_all(not detail)
    box.pack_start(detail_label, False, False, 0)
    box.title_label, box.detail_label = label, detail_label
    return box


# ---------------------------------------------------------------- window

class Window(Gtk.ApplicationWindow):
    # missing columns
    M_CHECK, M_TITLE, M_FOLDER, M_PATH, M_WHEN, M_MS, M_SIZE, M_BYTES, M_SOURCE, M_ID, M_UUID = range(11)
    # existing columns
    E_TITLE, E_FOLDER, E_PATH, E_WHEN, E_MS, E_SIZE, E_BYTES, E_ID, E_CHECK, E_MISSING, E_UUID = range(11)

    def __init__(self, app):
        super().__init__(application=app, title="Claude Profiles")
        settings = core.load_settings()
        size = settings.get("window")
        if isinstance(size, list) and len(size) == 2 and all(isinstance(v, int) for v in size):
            self.set_default_size(max(size[0], 640), max(size[1], 400))
        else:
            self.set_default_size(*DEFAULT_SIZE)
        if os.path.exists(ICON):
            self.set_icon_from_file(ICON)
        self.profiles, self.rows, self.accounts = [], {}, {}
        self.current, self.sessions, self.busy = None, None, 0
        self.missing_rows = {}
        self.source_filter = "*"
        self.connect("delete-event", self.on_close)

        self.build_header()
        paned = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        self.add(paned)
        paned.pack1(self.build_sidebar(), False, False)
        paned.pack2(self.build_content(), True, False)

        self.reload_profiles()
        GLib.timeout_add_seconds(3, self.tick)

    # ---- layout
    def build_header(self):
        bar = Gtk.HeaderBar(show_close_button=True)
        self.set_titlebar(bar)
        self.headerbar = bar

        self.refresh_button = Gtk.Button.new_from_icon_name("view-refresh-symbolic", Gtk.IconSize.BUTTON)
        self.refresh_button.set_tooltip_text("Quét lại")
        self.refresh_button.connect("clicked", lambda *_: self.reload_profiles())
        bar.pack_start(self.refresh_button)
        self.spinner = Gtk.Spinner()
        bar.pack_start(self.spinner)

        self.menu_button = Gtk.MenuButton()
        self.menu_button.set_image(Gtk.Image.new_from_icon_name("open-menu-symbolic", Gtk.IconSize.BUTTON))
        self.menu_button.set_tooltip_text("Khởi động lại, đóng app, đặt tên…")
        bar.pack_end(self.menu_button)

        self.folder_button = Gtk.Button(label="Mở ở thư mục…")
        self.folder_button.set_tooltip_text("Mở phiên Claude Code mới ở một thư mục")
        self.folder_button.connect("clicked", lambda *_: self.open_in_folder(self.current))
        bar.pack_end(self.folder_button)

        self.open_button = Gtk.Button(label="Mở app")
        self.open_button.get_style_context().add_class("suggested-action")
        self.open_button.connect("clicked", lambda *_: self.open_app(self.current))
        bar.pack_end(self.open_button)

    def build_sidebar(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.set_size_request(210, -1)
        self.listbox = Gtk.ListBox(selection_mode=Gtk.SelectionMode.BROWSE)
        self.listbox.connect("row-selected", self.on_row_selected)
        self.listbox.connect("button-press-event", self.on_list_button)
        scroll = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER, vexpand=True)
        scroll.add(self.listbox)
        box.pack_start(scroll, True, True, 0)
        add = Gtk.Button(label="Thêm profile", relief=Gtk.ReliefStyle.NONE, margin=6)
        add.set_image(Gtk.Image.new_from_icon_name("list-add-symbolic", Gtk.IconSize.BUTTON))
        add.set_always_show_image(True)
        add.connect("clicked", lambda *_: self.add_profile())
        box.pack_end(add, False, False, 0)
        return box

    def build_content(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, margin=12)
        self.pills = Gtk.Box(spacing=6)
        box.pack_start(self.pills, False, False, 0)

        top = Gtk.Box(spacing=8)
        self.stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.NONE)
        switcher = Gtk.StackSwitcher(stack=self.stack)
        top.pack_start(switcher, False, False, 0)
        self.search = Gtk.SearchEntry(placeholder_text="Lọc theo tên hoặc thư mục", width_chars=26)
        self.search.connect("search-changed", lambda *_: self.refilter())
        top.pack_end(self.search, False, False, 0)
        box.pack_start(top, False, False, 0)

        self.stack.add_titled(self.build_missing(), "missing", "Còn thiếu")
        self.stack.add_titled(self.build_existing(), "existing", "Đang có")
        box.pack_start(self.stack, True, True, 0)
        box.pack_start(self.build_bar(), False, False, 0)

        self.status = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.END, selectable=True)
        self.status.get_style_context().add_class("status")
        box.pack_start(self.status, False, False, 0)
        return box

    def make_view(self, model, columns, tooltip_column):
        sorted_model = Gtk.TreeModelSort(model=model)
        view = Gtk.TreeView(model=sorted_model, enable_search=False)
        view.set_tooltip_column(tooltip_column)
        for spec in columns:
            title, text_col, sort_col = spec[:3]
            kind = spec[3] if len(spec) > 3 else "text"
            cell = Gtk.CellRendererText()
            column = Gtk.TreeViewColumn(title, cell, text=text_col)
            column.set_sort_column_id(sort_col)
            column.set_resizable(True)
            if kind == "title":
                cell.set_property("ellipsize", Pango.EllipsizeMode.END)
                column.set_expand(True)
                column.set_min_width(160)
            elif kind == "folder":
                cell.set_property("ellipsize", Pango.EllipsizeMode.END)
                column.set_min_width(90)
                column.set_max_width(200)
            elif kind in ("num", "size"):
                cell.set_property("attributes", tnum_attrs())
                cell.set_property("foreground-rgba", Gdk.RGBA(0.5, 0.5, 0.5, 1))
                if kind == "size":
                    cell.set_property("xalign", 1.0)
            elif kind == "id":
                cell.set_property("family", "monospace")
                cell.set_property("scale", 0.9)
                cell.set_property("foreground-rgba", Gdk.RGBA(0.5, 0.5, 0.5, 0.7))
            view.append_column(column)
        return sorted_model, view

    def wrap_table(self, view, empty):
        stack = Gtk.Stack()
        scroll = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER, shadow_type=Gtk.ShadowType.IN)
        scroll.add(view)
        stack.add_named(scroll, "table")
        stack.add_named(empty, "empty")
        return stack

    def build_missing(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.missing_store = Gtk.ListStore(bool, str, str, str, str, float, str, float, str, str, str)
        self.missing_filter = self.missing_store.filter_new()
        self.missing_filter.set_visible_func(self.missing_visible)
        self.missing_sorted, view = self.make_view(self.missing_filter, [
            ("Tên", self.M_TITLE, self.M_TITLE, "title"),
            ("Thư mục", self.M_FOLDER, self.M_FOLDER, "folder"),
            ("Hoạt động", self.M_WHEN, self.M_MS, "num"),
            ("Sẽ chép", self.M_SIZE, self.M_BYTES, "size"),
            ("Nguồn", self.M_SOURCE, self.M_SOURCE),
            ("ID", self.M_ID, self.M_ID, "id"),
        ], self.M_PATH)
        toggle = Gtk.CellRendererToggle()
        toggle.connect("toggled", self.on_toggle)
        view.insert_column(Gtk.TreeViewColumn("", toggle, active=self.M_CHECK), 0)
        self.missing_sorted.set_sort_column_id(self.M_MS, Gtk.SortType.DESCENDING)
        self.missing_empty = empty_state("emblem-ok-symbolic", "Không thiếu phiên nào")
        self.missing_table = self.wrap_table(view, self.missing_empty)
        box.pack_start(self.missing_table, True, True, 0)

        return box

    def build_bar(self):
        bar = Gtk.Box(spacing=6)
        self.source_button = Gtk.MenuButton(label="Nguồn: mọi nguồn")
        bar.pack_start(self.source_button, False, False, 0)
        select_all = Gtk.Button(label="Chọn hết")
        select_all.set_tooltip_text("Chọn mọi phiên đang hiện theo bộ lọc")
        select_all.connect("clicked", lambda *_: self.select_visible(True))
        bar.pack_start(select_all, False, False, 0)
        clear = Gtk.Button(label="Bỏ chọn")
        clear.connect("clicked", lambda *_: self.select_visible(False, everything=True))
        bar.pack_start(clear, False, False, 0)
        self.selected_label = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.END)
        self.selected_label.set_attributes(tnum_attrs())
        bar.pack_start(self.selected_label, True, True, 6)
        self.import_button = Gtk.Button(label="Nhập phiên đã chọn")
        self.import_button.get_style_context().add_class("suggested-action")
        self.import_button.connect("clicked", lambda *_: self.import_selected())
        bar.pack_end(self.import_button, False, False, 0)
        return bar

    def build_existing(self):
        self.existing_store = Gtk.ListStore(str, str, str, str, float, str, float, str, bool, bool, str)
        self.existing_filter = self.existing_store.filter_new()
        self.existing_filter.set_visible_func(self.existing_visible)
        self.existing_sorted, view = self.make_view(self.existing_filter, [
            ("Tên", self.E_TITLE, self.E_TITLE, "title"),
            ("Thư mục", self.E_FOLDER, self.E_FOLDER, "folder"),
            ("Hoạt động", self.E_WHEN, self.E_MS, "num"),
            ("Dung lượng", self.E_SIZE, self.E_BYTES, "size"),
            ("ID", self.E_ID, self.E_ID, "id"),
        ], self.E_PATH)
        toggle = Gtk.CellRendererToggle()
        toggle.connect("toggled", self.on_toggle_existing)
        view.insert_column(Gtk.TreeViewColumn("", toggle, active=self.E_CHECK, visible=self.E_MISSING), 0)
        self.existing_sorted.set_sort_column_id(self.E_MS, Gtk.SortType.DESCENDING)
        view.connect("row-activated", self.on_existing_activated)
        self.existing_empty = empty_state("folder-symbolic", "Chưa có phiên nào")
        self.existing_table = self.wrap_table(view, self.existing_empty)
        return self.existing_table

    # ---- helpers
    def nickname(self, p):
        return core.nicknames().get(p.id, "")

    def set_busy(self, on, text=None):
        self.busy += 1 if on else -1
        (self.spinner.start if self.busy else self.spinner.stop)()
        if text is not None:
            self.status.set_text(text)
        self.update_actions()

    def run_long(self, text, work, done=None):
        """Run `work()` off the UI thread; `done(result_or_exception)` back on it."""
        self.set_busy(True, text)

        def thread():
            try:
                result = work()
            except Exception as error:  # noqa: BLE001 - shown to the user
                result = error
            GLib.idle_add(finish, result)

        def finish(result):
            self.set_busy(False, "")
            if isinstance(result, Exception):
                self.info("Không làm được", str(result))
            elif done:
                done(result)
            return False
        threading.Thread(target=thread, daemon=True).start()

    def dialog(self, kind, title, text, ok, cancel="Huỷ"):
        d = Gtk.MessageDialog(transient_for=self, modal=True, message_type=kind, text=title)
        d.format_secondary_text(text)
        if cancel:
            d.add_button(cancel, Gtk.ResponseType.CANCEL)
        button = d.add_button(ok, Gtk.ResponseType.OK)
        if cancel:
            button.get_style_context().add_class("suggested-action")
        d.set_default_response(Gtk.ResponseType.OK)
        answer = d.run() == Gtk.ResponseType.OK
        d.destroy()
        return answer

    def confirm(self, title, text, ok, cancel="Huỷ"):
        return self.dialog(Gtk.MessageType.QUESTION, title, text, ok, cancel)

    def info(self, title, text):
        self.dialog(Gtk.MessageType.INFO, title, text, "OK", cancel=None)

    # ---- profiles
    def reload_profiles(self):
        keep = self.current.id if self.current else core.load_settings().get("selected")
        for row in self.listbox.get_children():
            self.listbox.remove(row)
        self.profiles = core.discover()
        self.rows = {}
        for p in self.profiles:
            self.accounts[p.id] = p.account().account_id
            row = ProfileRow(p)
            self.rows[p.id] = row
            self.listbox.add(row)
        self.listbox.show_all()
        self.tick()
        target = self.rows.get(keep) or self.rows[self.profiles[0].id]
        self.current = None
        self.listbox.select_row(target)

    def tick(self):
        nicks = core.nicknames()
        for p in self.profiles:
            self.rows[p.id].update(nicks.get(p.id), self.accounts.get(p.id), processes.running_pid(p) is not None)
        self.update_header()
        self.update_actions()
        return True

    def update_header(self):
        p = self.current
        if not p:
            self.headerbar.set_title("Claude Profiles")
            self.headerbar.set_subtitle(None)
            return
        nick = self.nickname(p)
        pid = processes.running_pid(p)
        account = self.accounts.get(p.id)
        parts = ([p.label] if nick else []) + [account[:8] if account else "chưa đăng nhập"] + \
            (["chế độ bên thứ ba"] if p.is_3p else []) + [f"đang chạy · PID {pid}" if pid else "đang tắt"]
        self.headerbar.set_title(nick or p.label)
        self.headerbar.set_subtitle(" · ".join(parts))

    def update_actions(self):
        p = self.current
        running = bool(p and processes.running_pid(p))
        self.open_button.set_label("Đưa cửa sổ lên" if running else "Mở app")
        self.open_button.set_tooltip_text("Đưa cửa sổ Claude của profile này lên trước" if running
                                          else "Mở Claude ở profile này")
        for w in (self.open_button, self.folder_button, self.menu_button):
            w.set_sensitive(p is not None)
        if p:
            self.menu_button.set_popup(self.profile_menu(p, with_appearance=True))
        self.update_selected()

    def profile_menu(self, p, with_appearance=False):
        running = processes.running_pid(p) is not None
        menu = Gtk.Menu()

        def item(label, handler, sensitive=True):
            mi = Gtk.MenuItem(label=label)
            mi.set_sensitive(sensitive and not self.busy)
            mi.connect("activate", lambda *_: handler(p))
            menu.append(mi)
        if not with_appearance:
            item("Đưa cửa sổ lên" if running else "Mở app", self.open_app)
            item("Mở ở thư mục…", self.open_in_folder)
            menu.append(Gtk.SeparatorMenuItem())
        item("Khởi động lại…", self.restart, running)
        item("Đóng app…", self.quit_app, running)
        menu.append(Gtk.SeparatorMenuItem())
        item("Đặt tên gợi nhớ…", self.edit_nickname)
        item("Mở thư mục cấu hình", self.reveal_config)
        if with_appearance:
            menu.append(Gtk.SeparatorMenuItem())
            add = Gtk.MenuItem(label="Thêm profile")
            add.connect("activate", lambda *_: self.add_profile())
            menu.append(add)
            look = Gtk.MenuItem(label="Giao diện")
            sub = Gtk.Menu()
            current = core.load_settings().get("appearance", "system")
            group = None
            for key, label in (("system", "Theo hệ thống"), ("light", "Sáng"), ("dark", "Tối")):
                radio = Gtk.RadioMenuItem(label=label, group=group)
                group = radio
                radio.set_active(key == current)
                radio.connect("toggled", lambda w, k=key: w.get_active() and self.get_application().set_appearance(k))
                sub.append(radio)
            look.set_submenu(sub)
            menu.append(look)
        menu.show_all()
        return menu

    def on_list_button(self, listbox, event):
        if event.type == Gdk.EventType.BUTTON_PRESS and event.button == 3:
            row = listbox.get_row_at_y(int(event.y))
            if row:
                listbox.select_row(row)
                menu = self.profile_menu(row.profile)
                menu.attach_to_widget(listbox, None)
                menu.popup_at_pointer(event)
            return True
        return False

    def on_row_selected(self, _listbox, row):
        if row is None or (self.current and row.profile == self.current):
            return
        self.current = row.profile
        core.save_settings({"selected": row.profile.id})
        self.source_filter = "*"
        self.update_header()
        self.update_actions()
        self.scan()

    # ---- actions
    def open_app(self, p):
        running = processes.running_pid(p)
        processes.launch(p)
        self.status.set_text(f"Đã đưa cửa sổ {p.label} lên." if running else f"Đang mở {p.label}…")

    def open_in_folder(self, p):
        d = Gtk.FileChooserDialog(title=f"Chọn thư mục để mở phiên Claude Code mới trong {p.label}",
                                  transient_for=self, action=Gtk.FileChooserAction.SELECT_FOLDER)
        d.add_buttons("Huỷ", Gtk.ResponseType.CANCEL, f"Mở trong {p.label}", Gtk.ResponseType.OK)
        last = core.load_settings().get("lastFolder")
        if isinstance(last, str) and os.path.isdir(last):
            d.set_current_folder(last)
        if d.run() == Gtk.ResponseType.OK:
            folder = d.get_filename()
            core.save_settings({"lastFolder": folder})
            processes.launch(p, folder)
            self.status.set_text(f"Đã mở {p.label} ở {folder}.")
        d.destroy()

    def restart(self, p):
        if not self.confirm(f"Khởi động lại Claude ở {p.label}?",
                            "Các phiên Claude Code đang chạy trong app này sẽ bị ngắt.", "Khởi động lại"):
            return

        def work():
            if not processes.quit_app(p):
                raise RuntimeError(f"{p.label} chưa tắt sau 15 giây. Hãy đóng cửa sổ app bằng tay.")
            GLib.usleep(800000)
            processes.launch(p)
        self.run_long(f"Đang khởi động lại {p.label}…", work, lambda _r: self.tick())

    def quit_app(self, p):
        if not self.confirm(f"Đóng Claude ở {p.label}?",
                            "Các phiên Claude Code đang chạy trong app này sẽ bị ngắt.", "Đóng app"):
            return

        def work():
            if not processes.quit_app(p):
                raise RuntimeError(f"{p.label} chưa tắt sau 15 giây. Hãy đóng cửa sổ app bằng tay.")
        self.run_long(f"Đang đóng {p.label}…", work, lambda _r: self.tick())

    def edit_nickname(self, p):
        d = Gtk.MessageDialog(transient_for=self, modal=True, message_type=Gtk.MessageType.QUESTION,
                              text=f"Tên gợi nhớ cho {p.label}")
        d.format_secondary_text("Để trống để xoá.")
        d.add_button("Huỷ", Gtk.ResponseType.CANCEL)
        d.add_button("Lưu", Gtk.ResponseType.OK).get_style_context().add_class("suggested-action")
        d.set_default_response(Gtk.ResponseType.OK)
        entry = Gtk.Entry(text=self.nickname(p), activates_default=True, margin_start=12, margin_end=12)
        d.get_message_area().pack_start(entry, False, False, 0)
        entry.show()
        if d.run() == Gtk.ResponseType.OK:
            try:
                core.set_nickname(p.id, entry.get_text())
            except OSError as error:
                self.info("Không lưu được", str(error))
            self.tick()
        d.destroy()

    def reveal_config(self, p):
        target = p.user_data if os.path.isdir(p.user_data) else p.xdg
        subprocess.Popen(["xdg-open", target], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def add_profile(self):
        p = core.next_acc(self.profiles)
        if not self.confirm(f"Thêm profile {p.id}?",
                            f"Claude sẽ mở với dữ liệu riêng ở {p.user_data} và cấu hình Claude Code ở "
                            f"{p.config_dir}. Bạn tự đăng nhập trong cửa sổ đó.", "Thêm và mở"):
            return
        os.makedirs(p.config_dir, exist_ok=True)
        processes.launch(p)
        self.status.set_text(f"Đang mở {p.id}…")
        self.current = p
        GLib.timeout_add_seconds(2, lambda: (self.reload_profiles(), False)[1])

    # ---- sessions
    def scan(self):
        p = self.current
        if not p:
            return

        def work():
            return core.SessionWorld(core.discover()).analyze(p)

        def done(result):
            if p == self.current:
                self.show_sessions(result)
        self.run_long(None, work, done)

    def show_sessions(self, s):
        self.sessions = s
        self.accounts[s.profile.id] = s.account.account_id
        for child in self.pills.get_children():
            self.pills.remove(child)

        def pill(text, *classes):
            label = Gtk.Label(label=text)
            label.set_attributes(tnum_attrs())
            ctx = label.get_style_context()
            for c in ("pill",) + classes:
                ctx.add_class(c)
            self.pills.pack_start(label, False, False, 0)
        if s.store is None:
            pill("Chưa đăng nhập", "warning")
        else:
            pill(f"{len(s.existing)} đang có")
            pill(f"{len(s.missing)} còn thiếu · {core.format_size(s.missing_bytes)}",
                 *(("missing",) if s.missing else ()))
            pill(f"{s.deleted_skipped} đã xoá, không nhập")
            if s.no_transcript_skipped:
                pill(f"{s.no_transcript_skipped} thiếu transcript")
        self.pills.show_all()

        self.missing_store.clear()
        self.missing_rows = {}
        labels = {p.id: p.label for p in self.profiles}
        sources = []
        for m in s.missing:
            r = m.record
            source = labels.get(r.profile_id, r.profile_id)
            if r.profile_id not in sources:
                sources.append(r.profile_id)
            self.missing_store.append([False, r.title or "Không tên", os.path.basename(r.cwd.rstrip("/")) or r.cwd,
                                       r.cwd, core.format_date(r.last_activity_at), r.last_activity_at,
                                       core.format_size(m.bytes), m.bytes, source, r.short_id, r.id])
            self.missing_rows[r.id] = m
        # The profile itself as a source = its own sessions from an older org: show those first.
        self.source_filter = s.profile.id if s.profile.id in sources else "*"
        self.build_source_menu(sources, labels)

        self.existing_store.clear()
        for e in s.existing:
            r = e.record
            title = (r.title or "Không tên") + ("  · đã lưu trữ" if r.is_archived else "")
            self.existing_store.append([title, os.path.basename(r.cwd.rstrip("/")) or r.cwd, r.cwd,
                                        core.format_date(r.last_activity_at), r.last_activity_at,
                                        core.format_size(e.bytes), e.bytes, r.short_id, False, False, ""])
        for m in s.missing:
            r = m.record
            self.existing_store.append([(r.title or "Không tên") + "  · chưa có ở đây",
                                        os.path.basename(r.cwd.rstrip("/")) or r.cwd, r.cwd,
                                        core.format_date(r.last_activity_at), r.last_activity_at,
                                        core.format_size(m.bytes), m.bytes, r.short_id, False, True, r.id])
        self.existing_empty.detail_label.set_text("Profile này chưa đăng nhập." if s.store is None else "")
        self.existing_empty.detail_label.set_visible(s.store is None)
        self.update_header()
        self.refilter()

    def build_source_menu(self, sources, labels):
        menu = Gtk.Menu()
        group = None
        for key in ["*"] + sources:
            radio = Gtk.RadioMenuItem(label="Mọi nguồn" if key == "*" else labels.get(key, key), group=group)
            group = radio
            radio.set_active(key == self.source_filter)
            radio.connect("toggled", lambda w, k=key: w.get_active() and self.set_source(k))
            menu.append(radio)
        menu.show_all()
        self.source_button.set_popup(menu)
        self.source_labels = labels
        self.update_source_label()

    def set_source(self, key):
        self.source_filter = key
        self.update_source_label()
        self.refilter()

    def update_source_label(self):
        key = self.source_filter
        self.source_button.set_label("Nguồn: mọi nguồn" if key == "*" else f"Nguồn: {self.source_labels.get(key, key)}")

    def text_visible(self, model, it, cols):
        text = self.search.get_text().strip().lower()
        return not text or any(text in (model[it][c] or "").lower() for c in cols)

    def missing_visible(self, model, it, _data=None):
        if not self.text_visible(model, it, (self.M_TITLE, self.M_PATH)):
            return False
        if self.source_filter != "*":
            m = self.missing_rows.get(model[it][self.M_UUID])
            if m and m.record.profile_id != self.source_filter:
                return False
        return True

    def existing_visible(self, model, it, _data=None):
        if not self.text_visible(model, it, (self.E_TITLE, self.E_PATH)):
            return False
        if model[it][self.E_MISSING] and self.source_filter != "*":
            m = self.missing_rows.get(model[it][self.E_UUID])
            if m and m.record.profile_id != self.source_filter:
                return False
        return True

    def sync_checks(self):
        """One selection for both tabs: missing_store is the truth, the Đang có rows mirror it."""
        picked = {row[self.M_UUID] for row in self.missing_store if row[self.M_CHECK]}
        for row in self.existing_store:
            if row[self.E_MISSING]:
                row[self.E_CHECK] = row[self.E_UUID] in picked

    def refilter(self):
        self.missing_filter.refilter()
        self.existing_filter.refilter()
        s = self.sessions
        filtering = bool(self.search.get_text().strip()) or self.source_filter != "*"
        if s is not None and not s.missing:
            self.missing_empty.title_label.set_text("Không thiếu phiên nào")
            self.missing_empty.detail_label.set_text(
                "Mọi phiên ở các profile khác đã có ở đây, hoặc đã bị xoá có chủ đích.")
            self.missing_empty.detail_label.set_visible(True)
            self.missing_table.set_visible_child_name("empty")
        elif len(self.missing_filter) == 0 and filtering:
            self.missing_empty.title_label.set_text("Không có phiên nào khớp bộ lọc")
            self.missing_empty.detail_label.set_visible(False)
            self.missing_table.set_visible_child_name("empty")
        else:
            self.missing_table.set_visible_child_name("table")
        if s is not None and not s.existing and not s.missing:
            self.existing_empty.title_label.set_text("Chưa có phiên nào")
            self.existing_table.set_visible_child_name("empty")
        elif len(self.existing_filter) == 0:
            self.existing_empty.title_label.set_text("Không có phiên nào khớp bộ lọc")
            self.existing_empty.detail_label.set_visible(False)
            self.existing_table.set_visible_child_name("empty")
        else:
            self.existing_table.set_visible_child_name("table")
        self.update_selected()

    def on_toggle(self, _cell, path):
        it = self.missing_sorted.convert_iter_to_child_iter(self.missing_sorted.get_iter(path))
        it = self.missing_filter.convert_iter_to_child_iter(it)
        self.missing_store[it][self.M_CHECK] = not self.missing_store[it][self.M_CHECK]
        self.update_selected()

    def on_toggle_existing(self, _cell, path):
        it = self.existing_sorted.convert_iter_to_child_iter(self.existing_sorted.get_iter(path))
        it = self.existing_filter.convert_iter_to_child_iter(it)
        uuid = self.existing_store[it][self.E_UUID]
        for row in self.missing_store:
            if row[self.M_UUID] == uuid:
                row[self.M_CHECK] = not row[self.M_CHECK]
        self.update_selected()

    def select_visible(self, value, everything=False):
        if everything:
            for row in self.missing_store:
                row[self.M_CHECK] = value
        else:
            for row in self.missing_filter:
                child = self.missing_filter.convert_iter_to_child_iter(row.iter)
                self.missing_store[child][self.M_CHECK] = value
        self.update_selected()

    def chosen(self):
        return [self.missing_rows[row[self.M_UUID]] for row in self.missing_store if row[self.M_CHECK]]

    def update_selected(self):
        chosen = self.chosen() if hasattr(self, "missing_store") else []
        size = sum(m.bytes for m in chosen)
        self.selected_label.set_text(f"Đã chọn {len(chosen)} phiên · {core.format_size(size)}"
                                     if chosen else "Chưa chọn phiên nào")
        self.import_button.set_sensitive(bool(chosen) and not self.busy)
        if hasattr(self, "existing_store"):
            self.sync_checks()

    def on_existing_activated(self, view, path, _column):
        cwd = view.get_model()[path][self.E_PATH]
        if cwd and os.path.isdir(cwd):
            subprocess.Popen(["xdg-open", cwd], start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            self.info("Thư mục không còn", cwd or "")

    def import_selected(self):
        s, chosen = self.sessions, self.chosen()
        if not s or not chosen:
            return
        p = s.profile
        size = sum(m.bytes for m in chosen)
        live = [m for m in chosen if m.is_live()]
        warn = ""
        if live:
            names = ", ".join(f"“{m.record.title or m.record.short_id}”" for m in live[:3])
            warn = (f"\n\n{len(live)} phiên vừa được ghi trong vài phút qua ({names}) nên có thể đang chạy. "
                    "Bản chép sẽ dừng ở thời điểm này và không được cập nhật sau đó; nên đợi phiên kết thúc rồi nhập.")
        if not self.confirm(f"Nhập {len(chosen)} phiên vào {p.label}?",
                            f"Sẽ chép {core.format_size(size)} transcript sang {p.config_dir}/projects và thêm "
                            f"{len(chosen)} bản ghi vào thư mục tài khoản hiện tại. Thư mục tài khoản được sao lưu "
                            "trước khi ghi; không file nào bị ghi đè." + warn, "Nhập"):
            return

        def done(r):
            self.scan()
            text = (f"Đã thêm {len(r.added)} bản ghi và chép {len(r.copied)} mục transcript.\n"
                    f"Sao lưu ở {r.backup_dir}.")
            if r.skipped:
                text += f"\n{len(r.skipped)} mục đã có sẵn nên giữ nguyên."
            if processes.running_pid(p):
                text += ("\n\nClaude ở profile này đang chạy và chỉ đọc bản ghi lúc khởi động, "
                         "nên cần khởi động lại app mới thấy phiên mới.")
                if self.confirm("Đã nhập xong", text, "Khởi động lại…", "Để sau"):
                    self.restart(p)
            else:
                self.info("Đã nhập xong", text + "\n\nLần mở app tới sẽ thấy các phiên này.")
        self.run_long(f"Đang nhập {len(chosen)} phiên…", lambda: core.import_sessions(chosen, s), done)

    def on_close(self, *_):
        if not self.is_maximized():
            w, h = self.get_size()
            core.save_settings({"window": [w, h]})
        return False


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.FLAGS_NONE)
        self.system_dark = None

    def do_startup(self):
        Gtk.Application.do_startup(self)
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS.encode())
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider,
                                                 Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        settings = Gtk.Settings.get_default()
        self.system_dark = settings.get_property("gtk-application-prefer-dark-theme")
        self.apply_appearance(core.load_settings().get("appearance", "system"))

    def apply_appearance(self, key):
        dark = {"light": False, "dark": True}.get(key, self.system_dark)
        Gtk.Settings.get_default().set_property("gtk-application-prefer-dark-theme", dark)

    def set_appearance(self, key):
        core.save_settings({"appearance": key})
        self.apply_appearance(key)

    def do_activate(self):
        win = self.props.active_window or Window(self)
        win.show_all()
        win.present()


def main():
    GLib.set_prgname("claude-profiles")
    GLib.set_application_name("Claude Profiles")
    return App().run([])
