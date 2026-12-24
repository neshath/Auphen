"""Renders an animation page to a looping WebP, frame by frame.

    pip install playwright && playwright install chromium
    npm install && npm run bundle        # only for the 3D one
    python film.py 2d ../how-it-works-2d.webp

Needs ffmpeg and the Inter font.
"""
import base64
import pathlib
import subprocess
import sys

from playwright.sync_api import sync_playwright

FPS = 20
page_name, output = sys.argv[1:3]
here = pathlib.Path(__file__).resolve().parent
grab = "t => { draw(t); return document.getElementById('c').toDataURL('image/jpeg', 0.94).split(',')[1] }"

with sync_playwright() as playwright:
    browser = playwright.chromium.launch(args=["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--allow-file-access-from-files"])
    page = browser.new_page(viewport={"width": 1280, "height": 720})
    page.goto((here / f"{page_name}.html").as_uri())
    page.wait_for_function("window.draw && window.LEN")
    encoder = subprocess.Popen(
        ["ffmpeg", "-v", "error", "-y", "-f", "image2pipe", "-framerate", str(FPS), "-i", "-", "-vf", "scale=960:-2:flags=lanczos",
         "-c:v", "libwebp_anim", "-quality", "68", "-loop", "0", output],
        stdin=subprocess.PIPE,
    )
    for frame in range(round(page.evaluate("LEN") * FPS)):
        encoder.stdin.write(base64.b64decode(page.evaluate(grab, frame / FPS)))
    encoder.stdin.close()
    sys.exit(encoder.wait())
