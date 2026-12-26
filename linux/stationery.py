"""Shared native GTK components and semantic colour roles."""
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
from gi.repository import Gdk, Gtk, Pango

ROOT = Path(__file__).resolve().parent
NAMES = "paper sheet ink muted berry onberry blush teal seam danger".split()
LIGHT = "FFF8F3 FFFFFF 281B25 725C68 AD2851 FFFFFF F9DFE5 246B62 E9D8D6 A42830".split()
DARK = "191419 271F27 FFF5F1 D0B6C3 FF9BB3 281B25 492C39 84D6C4 4B3944 FFADB0".split()


class ReadingColumn(Gtk.LayoutManager):
    """A stable reading width inside a vertical scroller, including a voice preview."""
    width = 636

    def do_get_request_mode(self, widget):
        return Gtk.SizeRequestMode.HEIGHT_FOR_WIDTH

    def do_measure(self, widget, orientation, for_size):
        child = widget.get_first_child()
        if orientation == Gtk.Orientation.HORIZONTAL:
            minimum = child.measure(orientation, -1)[0]
            return minimum, max(minimum, self.width), -1, -1
        width = min(self.width, for_size) if for_size >= 0 else self.width
        return tuple(child.measure(orientation, width))

    def do_allocate(self, widget, width, height, baseline):
        child = widget.get_first_child()
        minimum = child.measure(Gtk.Orientation.HORIZONTAL, -1)[0]
        bounds = Gdk.Rectangle()
        bounds.width = min(width, max(minimum, self.width))
        bounds.x = (width - bounds.width) // 2
        bounds.y = 0
        bounds.height = height
        child.size_allocate(bounds, -1)


class Paper:
    def __init__(self):
        self.provider = Gtk.CssProvider()
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(), self.provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.settings = Gtk.Settings.get_default()
        self.mode = "System"
        self.settings.connect("notify::gtk-application-prefer-dark-theme", self.apply)
        self.settings.connect("notify::gtk-theme-name", self.apply)
        self.apply()

    def apply(self, *_):
        theme = self.settings.get_property("gtk-theme-name").lower()
        dark = self.mode == "Dark" or (self.mode == "System" and (
            self.settings.get_property("gtk-application-prefer-dark-theme") or "dark" in theme))
        colours = dict(zip(NAMES, DARK if dark else LIGHT))
        if "highcontrast" in theme:
            colours["seam"] = colours["muted"] = colours["ink"]
        tokens = "\n".join(f"@define-color {key} #{value};" for key, value in colours.items())
        self.provider.load_from_data((tokens + "\n" + (ROOT / "paper.css").read_text()).encode())


def box(horizontal=False, gap=16, style=None):
    panel = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL if horizontal else Gtk.Orientation.VERTICAL,
                    spacing=gap)
    if style:
        panel.add_css_class(style)
    return panel


def label(text, style=None):
    # User content is plain text even when it contains markup.
    item = Gtk.Label(label=text, xalign=0, wrap=True, wrap_mode=Pango.WrapMode.WORD_CHAR)
    item.set_max_width_chars(34 if style in ("title", "question") else 56)
    if style:
        item.add_css_class(style)
    return item


def action(title, callback, style="flat"):
    control = Gtk.Button(label=title)
    control.add_css_class(style)
    control.connect("clicked", lambda *_: callback())
    return control


def entry(title, initial="", secret=False):
    row = box(gap=6)
    caption = label(title, "hint")
    field = Gtk.Entry(text=initial, visibility=not secret)
    field.set_input_purpose(Gtk.InputPurpose.PIN if secret else Gtk.InputPurpose.FREE_FORM)
    field.update_property([Gtk.AccessibleProperty.LABEL], [title])
    caption.set_mnemonic_widget(field)
    row.append(caption)
    row.append(field)
    return row, field


def mark(size=58):
    image = Gtk.Image.new_from_file(str(ROOT.parent / "shared/notes.png"))
    image.set_pixel_size(size)
    image.set_halign(Gtk.Align.START)
    return image


def note(author, body, partner=False):
    panel = box(style="sheet", gap=10)
    panel.append(label(author, "companion" if partner else "label"))
    if body.get("text"):
        panel.append(label(body["text"]))
    if body.get("voice"):
        panel.append(label("Voice note", "hint"))
    reaction = {"heart": "Loved", "talk": "Let’s talk", "smile": "Made me smile"}.get(body.get("reaction"))
    if reaction:
        panel.append(label(reaction, "hint"))
    return panel


def inset(child, space):
    for side in ("top", "end", "bottom", "start"):
        getattr(child, "set_margin_" + side)(space)
    return child
