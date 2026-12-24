"""A small GTK app with known buttons. Every click is written to the file given as an argument."""
import sys

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk  # noqa: E402

LOG = open(sys.argv[1], "w", buffering=1)


def add_buttons(box, titles):
    for title in titles:
        button = Gtk.Button(label=title)
        button.connect("clicked", lambda _, name=title: LOG.write(name + "\n"))
        box.pack_start(button, False, False, 0)


window = Gtk.Window(title="Auphen sample")
window.set_default_size(1000, 640)
window.connect("destroy", Gtk.main_quit)
page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20, margin=30)
window.add(page)
top = Gtk.Box(spacing=8)
bottom = Gtk.Box(spacing=8)
add_buttons(top, ["New", "Open", "Save", "Share", "Export", "Print", "Undo", "Redo"])
add_buttons(bottom, ["Delete", "Cancel", "Send", "Close"])
page.pack_start(top, False, False, 0)
page.pack_start(Gtk.Entry(text="Name"), False, False, 0)
page.pack_start(Gtk.CheckButton(label="Wrap lines"), False, False, 0)
page.pack_end(bottom, False, False, 0)
window.show_all()
Gtk.main()
