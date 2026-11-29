#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Builds the iOS app icon from the provided square icon image (media/icon.png):
scaled to 1024 x 1024, without transparency (App Store rule). No new artwork.

    python3 ios/scripts/make-icon.py
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
src = Image.open(os.path.join(ROOT, 'media', 'icon.png')).convert('RGB')
out = os.path.join(ROOT, 'ios', 'PhantomKingdom', 'Assets.xcassets', 'AppIcon.appiconset', 'AppIcon.png')
src.resize((1024, 1024), Image.LANCZOS).save(out, optimize=True)
print('wrote', out)
