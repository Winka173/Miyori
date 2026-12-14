"""Register Keobong rig artwork and render inspection sheets.

Usage: python tool/chibi/rig_parts.py an C:/path/to/miyori-rig [--install]
The work folder holds the image-generation sheets and receives full-size PNGs.
Registered contours use original stand-canvas coordinates. The visible paint
comes from the shipped WebP; separately drawn paint completes occluded areas.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageOps
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / 'assets' / 'illustrations' / 'keobong'
SIZE = 600, 850
SUPERSAMPLE = 3
INK = (96, 49, 43, 255)
SIDES = ('l', 'r')
BODY = ['hair-back', 'leg-l', 'leg-r', 'torso', 'arm-l', 'arm-r', 'head']
EYE_PARTS = [f'{part}-{side}' for part in ('eye-white', 'pupil', 'lid') for side in SIDES]
BROWS = [f'brow-{side}-{kind}' for kind in ('neutral', 'angry', 'sad') for side in SIDES]
MOUTHS = ['smile', 'open', 'o', 'wide', 'flat', 'frown', 'pout', 'e', 'm']
FACE = [*EYE_PARTS, *BROWS, *(f'mouth-{mouth}' for mouth in MOUTHS), 'blush']
ORDER = [*BODY, *FACE[:-1], 'blush', 'hair-front']

# Trace across the middle of existing ink or along strand boundaries. Hidden
# contours below extend under the other parts and are independent of these cuts.
AN = {
    'head_joint': (303, 473), 'torso_joint': (301, 650),
    'arm_joints': {'r': (238, 503), 'l': (369, 503)},
    'leg_joints': {'r': (244, 669), 'l': (359, 669)},
    'jaw': 'M 0 444 L 181 444 C 200 461 236 472 270 476 L 287 470 L 318 470 L 334 476 C 378 473 407 458 426 444 L 600 444 L 600 850 L 0 850',
    'rear': 'M 0 287 L 87 287 C 76 318 83 341 115 350 Q 99 368 103 390 L 0 390 M 503 278 L 600 278 L 600 389 L 504 386 Q 504 365 486 350 C 508 338 509 298 503 278',
    'fringe': 'M 0 0 L 600 0 L 600 345 L 488 350 C 478 355 460 379 440 387 C 432 389 434 378 435 365 C 437 350 431 329 433 312 C 425 321 423 316 424 308 C 423 260 399 224 371 215 C 360 276 332 309 305 319 C 296 322 303 313 312 298 C 293 309 275 323 252 322 C 244 321 250 314 252 304 C 254 293 256 278 257 266 C 237 282 207 306 193 305 L 194 289 C 186 296 179 302 173 303 C 166 349 170 366 173 382 C 174 393 156 380 151 376 C 145 370 139 357 123 349 L 0 349',
    'legs': 'M 0 710 L 206 706 C 228 712 267 718 289 710 Q 299 709 300 697 '
            'Q 305 709 312 710 C 337 716 376 713 397 708 L 600 710 L 600 850 L 0 850',
    'arm_cuts': {
        'r': 'M 145 486 L 237 474 Q 258 471 264 491 Q 258 509 245 519 C 231 546 223 588 220 614 C 218 631 216 647 209 667 L 132 667',
        'l': 'M 455 486 L 365 475 Q 345 471 341 492 Q 346 509 361 520 C 372 550 382 587 385 615 C 387 631 389 650 395 667 L 455 667',
    },
    'scalp': 'M 146 285 C 137 174 211 125 298 124 C 388 117 456 167 460 259 C 464 301 446 350 447 408 L 156 414 Q 166 365 146 285',
    'neck': 'M 264 471 Q 267 448 303 447 Q 340 448 342 471 Q 337 487 304 503 Q 278 489 264 471 Z',
    'body_top': 'M 248 474 Q 269 460 278 468 Q 283 487 304 503 Q 327 491 333 468 Q 358 464 376 488 '
                'C 381 507 365 518 366 536 Q 381 563 385 624 Q 367 648 302 648 Q 241 648 218 626 '
                'Q 226 578 235 537 C 233 518 215 499 248 474',
    'body_line': 'M 274 470 C 243 471 225 490 230 511 Q 235 520 235 537 '
                 'M 333 470 C 361 472 381 490 374 510 Q 366 523 366 537',
    'caps': {
        'r': 'M 189 543 Q 205 488 236 476 Q 251 464 264 476 Q 274 486 262 502 Q 251 520 241 549 L 229 575 Z',
        'l': 'M 414 542 Q 396 489 367 476 Q 350 465 340 478 Q 332 491 343 503 Q 354 520 363 550 L 376 575 Z',
    },
    'cap_lines': {
        'r': 'M 246 480 Q 261 484 257 498 Q 246 520 243 544',
        'l': 'M 357 481 Q 345 485 348 498 Q 358 522 362 546',
    },
    'hip_fills': {
        'r': 'M 219 736 L 218 695 C 219 680 234 661 250 659 C 270 656 287 671 289 690 L 283 754 Z',
        'l': 'M 317 751 L 311 690 C 312 673 328 659 346 659 C 364 659 380 677 380 696 L 378 736 Z',
    },
    'rear_fill': 'M 84 315 C 82 257 132 219 158 163 C 190 100 248 90 302 99 C 392 87 443 143 468 185 C 489 216 523 276 515 315 C 521 355 480 379 469 383 C 461 373 456 368 450 364 C 428 399 401 407 390 399 Q 307 441 221 399 C 201 403 168 385 155 365 L 134 375 C 107 373 86 356 84 315',
    'face_boxes': {'eye-white-r': (179, 304, 267, 393), 'eye-white-l': (341, 304, 431, 393),
                   'brow-r-neutral': (187, 253, 257, 286), 'brow-l-neutral': (354, 250, 426, 288),
                   'mouth-smile': (269, 386, 340, 450)},
    'pupil_paths': {
        'r': 'M 207 334 C 213 319 224 313 235 313 C 253 312 263 329 263 349 C 265 371 252 390 233 391 C 216 391 202 375 202 355 C 202 346 204 339 207 334',
        'l': 'M 354 331 C 361 318 369 312 379 313 C 399 311 409 331 408 350 C 410 370 397 390 377 391 C 358 390 347 373 348 353 Q 348 339 354 331',
    },
    'eye_centers': {'r': (233, 351), 'l': (378, 351)},
    'eye_travel': {'r': (4, 2), 'l': (4, 2)}, 'right_brow': (225, 269, 59, 21),
    'mouth': (304, 416), 'blush': [(197, 405), (411, 404)],
}
MINH = {
    'head_joint': (300, 443), 'torso_joint': (300, 638),
    'arm_joints': {'r': (221, 475), 'l': (380, 475)},
    'leg_joints': {'r': (245, 656), 'l': (354, 656)},
    'regions': {
        'head': 'M 157 306 C 124 306 105 335 106 359 C 104 390 133 405 166 403 '
                'C 188 427 236 442 271 445 Q 299 443 332 445 C 379 440 413 427 433 402 '
                'C 463 408 491 388 493 359 Q 492 326 468 314 L 436 169 L 168 161 Z',
        'torso': 'M 271 443 Q 220 435 200 461 C 187 483 198 500 208 504 Q 228 518 237 521 '
                 'C 220 552 182 604 152 658 C 177 678 202 690 229 695 C 259 705 329 707 372 697 '
                 'C 403 689 428 675 448 658 C 424 616 379 545 363 521 '
                 'Q 389 514 400 500 C 417 476 398 453 377 445 Q 349 436 328 443 '
                 'L 321 437 L 281 437 Z',
        'leg-r': 'M 219 684 Q 250 693 301 694 L 301 850 L 194 850 L 194 753 Z',
        'leg-l': 'M 301 694 Q 351 693 375 683 L 404 755 L 404 850 L 301 850 Z',
    },
    'fringe': 'M 85 297 C 74 268 98 187 134 145 C 183 78 242 58 305 64 '
              'C 382 62 452 101 479 168 Q 498 168 503 191 Q 508 210 495 224 '
              'C 480 247 478 284 482 304 C 478 326 465 350 444 356 L 435 361 '
              'C 433 350 437 325 437 305 C 415 284 379 210 357 177 '
              'C 352 218 317 282 251 283 Q 238 284 247 273 Q 263 249 269 228 '
              'C 230 269 194 286 165 294 C 163 313 161 343 168 355 '
              'Q 173 368 160 362 Q 130 350 114 323 Q 100 329 99 319 Z',
    'arm_cuts': {
        'r': 'M 202 460 Q 220 438 241 445 Q 253 452 252 469 Q 248 498 237 530 '
             'C 216 557 195 583 185 609 C 164 612 151 607 147 593 Q 142 566 168 548 '
             'L 204 506 Q 184 482 202 460',
        'l': 'M 398 460 Q 380 439 359 445 Q 347 451 348 470 Q 353 498 363 529 '
             'C 382 554 405 584 413 609 Q 438 614 449 599 Q 462 572 433 548 '
             'L 397 503 Q 416 484 398 460',
    },
    'scalp': 'M 152 276 C 149 186 210 126 300 123 C 390 120 453 183 451 264 '
             'L 442 393 L 158 393 Z',
    'neck': 'M 264 445 Q 264 419 299 418 Q 336 419 337 445 Q 332 469 299 469 Q 272 467 264 445 Z',
    'body_top': 'M 267 438 Q 280 440 299 451 Q 327 438 336 438 '
                'C 371 439 370 466 369 501 Q 357 520 375 541 L 418 618 '
                'L 182 618 L 226 541 Q 243 520 231 501 C 224 466 231 439 267 438',
    'body_line': 'M 269 442 Q 226 436 232 477 Q 235 505 237 526 '
                 'M 332 440 Q 374 436 368 479 Q 365 505 363 526',
    'caps': {
        'r': 'M 199 490 C 194 473 209 452 230 442 Q 255 431 258 455 Q 258 475 240 501 L 220 512 Z',
        'l': 'M 401 490 C 405 474 391 451 371 442 Q 347 432 342 455 Q 341 476 360 501 L 381 512 Z',
    },
    'cap_lines': {
        'r': 'M 239 441 Q 259 441 256 460 Q 251 477 244 492',
        'l': 'M 361 441 Q 342 440 344 460 Q 349 477 357 492',
    },
    'hip_fills': {
        'r': 'M 224 722 L 221 680 Q 220 653 246 638 Q 261 633 276 644 Q 292 657 294 681 L 294 724 Z',
        'l': 'M 309 723 L 310 681 Q 312 656 326 644 Q 342 633 358 640 Q 378 653 376 681 L 370 725 Z',
    },
    'rear_fill': 'M 77 482 C 89 428 85 380 80 324 C 65 185 136 89 231 70 '
                 'C 345 42 462 80 495 182 C 515 241 506 356 515 431 C 519 475 550 533 533 581 '
                 'Q 522 614 490 627 L 493 610 C 463 650 388 670 300 658 '
                 'C 219 666 130 654 106 615 L 109 627 C 62 614 40 576 58 528 Z',
    'body_color': (250, 175, 184, 255),
    'skin_swatch': (161, 129, 352, 302),
    'rear_swatch': (1120, 163, 1416, 512),
    'cap_swatches': {'r': ((247, 667, 309, 717), (248, 172, 183)),
                     'l': ((673, 665, 742, 723), (240, 155, 171))},
    'face_boxes': {'eye-white-r': (173, 278, 265, 366), 'eye-white-l': (341, 278, 433, 366),
                   'brow-r-neutral': (192, 225, 270, 258), 'brow-l-neutral': (350, 227, 420, 256),
                   'mouth-smile': (267, 360, 341, 425)},
    'pupil_paths': {
        'r': 'M 206 308 C 212 294 221 287 234 287 C 253 288 263 305 263 326 '
             'C 263 347 250 363 232 364 C 214 365 202 351 201 333 Q 200 317 206 308',
        'l': 'M 353 304 C 358 294 367 286 377 286 C 397 285 407 305 407 325 '
             'C 407 346 394 363 375 364 C 355 364 345 346 347 328 Q 346 315 353 304',
    },
    'eye_centers': {'r': (232, 325), 'l': (375, 325)},
    'eye_travel': {'r': (4, 2), 'l': (4, 2)}, 'right_brow': (225, 239, 59, 21),
    'mouth': (304, 392), 'blush': [(195, 380), (408, 380)],
}
CHARACTERS = {'an': AN, 'minh': MINH}

EXPRESSION_SHEETS = {
    'an': {
        'mouths': {
            'open': ((130, 195, 386, 433), 69, 57, 0),
            'o': ((526, 193, 735, 435), 38, 48, -1),
            'wide': ((850, 189, 1155, 446), 92, 54, 0),
            'flat': ((164, 615, 351, 723), 43, 6, -7),
            'frown': ((509, 610, 731, 720), 46, 15, -5),
            'pout': ((897, 601, 1100, 757), 40, 25, -3),
            'm': ((500, 940, 752, 1080), 48, 11, -6),
        },
        'teeth': (147, 910, 350, 1127),
        'lids': {'r': (822, 955, 987, 1088), 'l': (1003, 955, 1176, 1088)},
    },
    'minh': {
        'mouths': {
            'open': ((197, 149, 457, 363), 68, 56, 0),
            'o': ((666, 121, 863, 366), 37, 47, -1),
            'wide': ((1060, 136, 1365, 368), 88, 55, 0),
            'flat': ((219, 508, 420, 566), 43, 6, -6),
            'frown': ((672, 481, 857, 578), 43, 15, -5),
            'pout': ((1135, 489, 1310, 598), 39, 20, -4),
            'e': ((161, 707, 473, 921), 61, 31, -4),
            'm': ((638, 753, 863, 869), 44, 13, -6),
        },
        'lids': {'r': (950, 735, 1185, 857), 'l': (1214, 735, 1447, 857)},
    },
}


def blank():
    return Image.new('RGBA', SIZE)


def path_mask(path, stroke=0):
    """Rasterize absolute M/L/Q/C commands, including multiple closed subpaths."""
    image = Image.new('L', tuple(axis * SUPERSAMPLE for axis in SIZE))
    draw = ImageDraw.Draw(image)
    points = []

    def finish():
        if not points:
            return
        scaled = [tuple(round(c * SUPERSAMPLE) for c in point) for point in points]
        if stroke:
            draw.line(scaled, fill=255, width=round(stroke * SUPERSAMPLE), joint='curve')
        else:
            draw.polygon(scaled, fill=255)

    tokens = iter(path.split())
    for command in tokens:
        if command == 'Z':
            continue
        knots = { 'M': 1, 'L': 1, 'Q': 2, 'C': 3 }[command]
        controls = [np.array((float(next(tokens)), float(next(tokens)))) for _ in range(knots)]
        if command == 'M':
            finish()
            points = controls
        elif command == 'L':
            points.extend(controls)
        else:
            start = points[-1]
            for t in np.linspace(0, 1, 25)[1:]:
                if command == 'Q':
                    point = (1-t)**2 * start + 2*(1-t)*t * controls[0] + t*t * controls[1]
                else:
                    point = (1-t)**3 * start + 3*t*(1-t)**2 * controls[0] + 3*t*t*(1-t) * controls[1] + t**3 * controls[2]
                points.append(point)
    finish()
    return image.resize(SIZE, Image.Resampling.LANCZOS)


def inside(path):
    return np.asarray(path_mask(path)) >= 128


def paint(path, color, stroke=0):
    image = Image.new('RGBA', SIZE, color)
    image.putalpha(path_mask(path, stroke))
    return image


def source_owners(config):
    if 'regions' in config:
        owner = np.full(SIZE[::-1], 'hair-back', dtype='U12')
        for name in ('leg-r', 'leg-l', 'torso', 'head'):
            region = inside(config['regions'][name])
            if name == 'torso':
                region |= ndimage.binary_dilation(region, iterations=2) & (owner == 'hair-back')
            owner[region] = name
    else:
        owner = np.full(SIZE[::-1], 'head', dtype='U12')
        owner[inside(config['jaw'])] = 'torso'
        legs = inside(config['legs'])
        xs = np.arange(SIZE[0])
        owner[legs & (xs < 300)] = 'leg-r'
        owner[legs & (xs >= 300)] = 'leg-l'
    # Keep the boundary antialiasing with the hair, including the outermost
    # skin-colored pixels from the flattened fringe edge.
    fringe = ndimage.binary_dilation(inside(config['fringe']), iterations=4)
    owner[fringe] = 'hair-front'
    if 'rear' in config:
        owner[inside(config['rear'])] = 'hair-back'
    for side in SIDES:
        region = inside(config['arm_cuts'][side])
        if 'regions' in config:
            region |= ndimage.binary_dilation(region, iterations=2) & (owner == 'hair-back')
        owner[region & (owner != 'head')] = f'arm-{side}'
    return owner


def register(base, ref, visible, blocked):
    """Put shipped pixels over painted underlap, keeping the original edge alpha."""
    out = np.array(base)
    out[blocked] = 0
    out[visible] = ref[visible]
    components, _ = ndimage.label(out[:, :, 3] > 35)
    attached = np.unique(components[visible & (ref[:, :, 3] > 35)])
    restored = (components != 0) & ~np.isin(components, attached)
    out[ndimage.binary_dilation(restored) & ~visible] = 0
    out[out[:, :, 3] == 0] = 0
    return Image.fromarray(out, 'RGBA')


def crop_generated(sheet, box):
    """Isolate the main connected painted shape and retain its antialiased edge."""
    crop = sheet.crop(box).convert('RGBA')
    data = np.array(crop)
    alpha = data[:, :, 3]
    labels, _ = ndimage.label(alpha >= 155)
    sizes = np.bincount(labels.ravel())
    if len(sizes) == 1:
        raise ValueError(f'No painted item in generated crop {box}')
    sizes[0] = 0
    main = labels == sizes.argmax()
    keep = ndimage.binary_dilation(main, iterations=3)
    alpha[~keep] = 0
    crop = Image.fromarray(data, 'RGBA')
    return crop.crop(crop.getbbox())


def color_field(image, box, size, target):
    """Use the generated cel paint as a color field inside a registered contour."""
    swatch = image.crop(box).convert('RGB').resize(size, Image.Resampling.BICUBIC)
    pixels = np.asarray(swatch).astype(float)
    pixels += np.asarray(target) - np.median(pixels.reshape((-1, 3)), axis=0)
    return Image.fromarray(np.uint8(np.clip(pixels, 0, 255))).convert('RGBA')


def shaded_fill(sheet, box, path, bounds, target):
    mask = path_mask(path)
    x0, y0, x1, y1 = bounds
    swatch = color_field(sheet, box, (x1-x0, y1-y0), target)
    image = blank()
    image.paste(swatch, (x0, y0))
    image.putalpha(mask)
    return image


def long_hair_fill(generated, cfg, ref, owner):
    base = shaded_fill(generated, cfg['rear_swatch'], cfg['rear_fill'],
                       (46, 55, 547, 665), (128, 69, 48))
    color = ref[:, :, :3].astype(float)
    red, green = color[:, :, 0], color[:, :, 1]
    seeds = ndimage.binary_erosion((owner == 'hair-back') & (ref[:, :, 3] == 255), iterations=5)
    seeds &= (red > 105) & (red < 187) & (green < 113) & (red-green > 25)
    # Match the paint directly beside the arm and dress, where a rotation
    # exposes it. Use the generated strand field toward the covered center.
    wide = ndimage.gaussian_filter(seeds.astype(float), 26)
    local = ndimage.gaussian_filter(seeds.astype(float), 10)
    data = np.array(base)
    for c in range(3):
        values = color[:, :, c] * seeds
        broad = ndimage.gaussian_filter(values, 26) / np.maximum(wide, 1e-8)
        near = ndimage.gaussian_filter(values, 10) / np.maximum(local, 1e-8)
        weight = np.minimum(1, local * 11)
        paint_color = near * weight + broad * (1-weight)
        strength = np.minimum(.96, wide * 120)
        data[:, :, c] = np.uint8(np.clip(paint_color * strength + data[:, :, c] * (1-strength), 0, 255))
    return Image.fromarray(data, 'RGBA')


def face_backing(ref, owner, config):
    """Remove ink and eye whites using neighbouring face paint at low frequency."""
    rgb = ref[:, :, :3].astype(float)
    face = owner == 'head'
    marks = {}
    union = np.zeros(face.shape, dtype=bool)
    red, green, blue = (rgb[:, :, c] for c in range(3))
    for name, (x0, y0, x1, y1) in config['face_boxes'].items():
        region = np.zeros(face.shape, dtype=bool)
        region[y0:y1, x0:x1] = face[y0:y1, x0:x1]
        if name.startswith('eye-white'):
            pigment = ((red < 195) & (red-green > 18)) | ((green > 232) & (green-blue < 15))
        elif name.startswith('brow'):
            pigment = (red < 185) & (red-green > 24)
        else:
            pigment = ((red < 186) | (red-green > 78)) & (red-blue > 30)
        components, _ = ndimage.label(region & pigment)
        sizes = np.bincount(components.ravel())
        selected = np.flatnonzero(sizes[1:] > (25 if name.startswith('eye-white') else 8)) + 1
        core = ndimage.binary_fill_holes(np.isin(components, selected))
        marks[name] = region & ndimage.binary_dilation(core, iterations=3)
        union |= marks[name]
    skin = face & ~union & (rgb[:, :, 0] > 209) & (rgb[:, :, 1] > 144) & (ref[:, :, 3] == 255)
    skin = ndimage.binary_erosion(face, iterations=3) & skin
    estimate = np.zeros_like(rgb)
    denominator = ndimage.gaussian_filter(skin.astype(float), 13)
    for c in range(3):
        estimate[:, :, c] = ndimage.gaussian_filter(rgb[:, :, c] * skin, 13) / np.maximum(denominator, 1e-8)
    clean = ref.copy()
    # Fade back to the real cheek and forehead outside the eye/ink footprint.
    weight = np.minimum(1, ndimage.distance_transform_edt(union) / 2)[:, :, None]
    repaired = rgb * (1 - weight) + estimate * weight
    clean[union, :3] = np.uint8(np.clip(np.round(repaired[union]), 0, 255))
    return clean, marks


def recover_mark(visible, backing, region):
    """Solve for a portable, soft-alpha decal over its clean backing."""
    src = visible[:, :, :3].astype(float)
    base = backing[:, :, :3].astype(float)
    delta = src - base
    feasible = np.max(np.where(delta >= 0, delta / np.maximum(255 - base, 1),
                               -delta / np.maximum(base, 1)), axis=2)
    contrast = np.max(np.abs(delta), axis=2)
    alpha = np.where(region, np.minimum(1, np.maximum(feasible, contrast / 48)), 0)
    color = base + delta / np.maximum(alpha[:, :, None], 1e-8)
    out = np.dstack((np.clip(color, 0, 255), alpha * 255))
    out[alpha == 0] = 0
    return Image.fromarray(np.uint8(np.round(out)), 'RGBA')


def cut_eyes(ref, clean, marks, config):
    eyes = {}
    for side in SIDES:
        name = f'eye-white-{side}'
        region = marks[name]
        footprint = np.asarray(path_mask(config['pupil_paths'][side])).astype(float) / 255
        red, green, blue = (ref[:, :, c].astype(float) for c in range(3))
        ink = (red < 191) & (red-green > 16) & (red-blue > 16)
        cx, cy = config['eye_centers'][side]
        yy, xx = np.ogrid[:SIZE[1], :SIZE[0]]
        lid_edge = cy - 34 + .008 * (xx - cx)**2
        pupil_core = ndimage.binary_fill_holes((footprint >= .45) & ink & (yy >= lid_edge))
        pupil = ndimage.binary_dilation(pupil_core) & region
        white = ref.copy()
        white[pupil, :3] = (255, 249, 244)
        # The lash above the iris is part of the socket. Put a thin layer of
        # its original warm brown beneath the moving iris at the top edge.
        white[pupil & (yy <= lid_edge), :3] = (89, 43, 34)
        iris = recover_mark(ref, white, pupil)
        socket = np.array(recover_mark(white, clean, region))
        dx, dy = config['eye_travel'][side]
        # The source irises reach the skin edge. The eye socket includes a
        # small, skin-matched rim to hold the moving iris at each travel limit.
        rim = ndimage.maximum_filter(np.array(iris)[:, :, 3] > 24, size=(2*dy+1, 2*dx+1))
        socket[rim, :3] = white[rim, :3]
        socket[rim, 3] = 255
        eyes[name] = Image.fromarray(socket, 'RGBA')
        eyes[f'pupil-{side}'] = iris
    return eyes


def body_layers(ref, clean, owner, cfg, generated):
    opaque = ref[:, :, 3] == 255
    layers = {}
    paint_bases = {
        'hair-back': paint(cfg['rear_fill'], (111, 58, 40, 255)),
        'head': shaded_fill(generated, cfg.get('skin_swatch', (158, 140, 385, 328)), cfg['scalp'],
                            (130, 113, 472, 420), (255, 222, 200)),
        'torso': blank(),
    }
    if 'rear_swatch' in cfg:
        paint_bases['hair-back'] = long_hair_fill(generated, cfg, ref, owner)
    torso = paint_bases['torso']
    torso.alpha_composite(paint(cfg['body_top'], cfg.get('body_color', (166, 206, 237, 255))))
    torso.alpha_composite(paint(cfg['body_line'], INK, stroke=7))
    torso.alpha_composite(paint(cfg['neck'], (255, 207, 178, 255)))
    for side in SIDES:
        paint_bases[f'leg-{side}'] = paint(cfg['hip_fills'][side], (255, 217, 192, 255))
        swatches = {'r': ((257, 659, 317, 716), (164, 203, 235)),
                    'l': ((663, 650, 730, 716), (154, 195, 230))}
        box, tone = cfg.get('cap_swatches', swatches)[side]
        bounds = (180, 423, 275, 585) if side == 'r' else (330, 423, 419, 585)
        cap = shaded_fill(generated, box, cfg['caps'][side], bounds, tone)
        cap.alpha_composite(paint(cfg['cap_lines'][side], INK, stroke=6.5))
        paint_bases[f'arm-{side}'] = cap

    # Lower artwork can be restored only where something later covers it at rest.
    # This also preserves the original transparent silhouette exactly.
    indices = {name: index for index, name in enumerate([*BODY, 'hair-front'])}
    rank = np.zeros(owner.shape, dtype=np.uint8)
    for name, index in indices.items():
        rank[owner == name] = index
    for name, index in indices.items():
        base = paint_bases.get(name, blank())
        layers[name] = register(base, clean if name == 'head' else ref, owner == name,
                                (rank <= index) | ~opaque)
    return layers


def place(image, center, width, height=None):
    if height is None:
        height = round(image.height * width / image.width)
    result = blank()
    resized = image.resize((width, height), Image.Resampling.LANCZOS)
    result.paste(resized, (round(center[0] - width/2), round(center[1] - height/2)))
    return result


def variants(cfg, sheet, cells):
    layers = {}
    mx, my = cfg['mouth']
    for name, (box, w, h, dy) in cells['mouths'].items():
        layers[f'mouth-{name}'] = place(crop_generated(sheet, box), (mx, my + dy), w, h)
    if 'teeth' in cells:
        # An's generated E was letter-shaped. Fit its teeth paint to a single
        # closed outline for the talking opening.
        teeth = crop_generated(sheet, cells['teeth'])
        tx, ty = mx, my - 4
        e = paint(f'M {tx-28} {ty-8} Q {tx} {ty-15} {tx+28} {ty-8} '
                  f'Q {tx+34} {ty+1} {tx+22} {ty+10} Q {tx} {ty+18} {tx-22} {ty+10} Q {tx-34} {ty+1} {tx-28} {ty-8}', INK)
        teeth_color = teeth.getpixel((teeth.width // 2, round(teeth.height * .2)))[:3]
        layers['mouth-e'] = Image.alpha_composite(e, paint(
            f'M {tx-23} {ty-5} Q {tx} {ty-11} {tx+23} {ty-5} Q {tx+20} {ty+4} {tx+14} {ty+5} '
            f'Q {tx} {ty+7} {tx-14} {ty+5} Q {tx-20} {ty+4} {tx-23} {ty-5}', (*teeth_color, 255)))
    for side, box in cells['lids'].items():
        x, y = cfg['eye_centers'][side]
        lid = crop_generated(sheet, box)
        layers[f'lid-{side}'] = place(lid, (x, y-1), 63, 19)
        bx = x - 12 if side == 'r' else x + 12
        by = cfg['face_boxes'][f'brow-{side}-neutral'][1] + 15
        sign = 1 if side == 'r' else -1
        outer, inner = bx-28*sign, bx+28*sign
        layers[f'brow-{side}-angry'] = paint(
            f'M {outer} {by-3} Q {bx} {by-2} {inner} {by+16} '
            f'Q {inner+3*sign} {by+22} {inner-5*sign} {by+21} Q {bx} {by+11} {outer} {by+3}', INK)
        layers[f'brow-{side}-sad'] = paint(
            f'M {outer} {by+16} Q {bx} {by+7} {inner-8*sign} {by-5} '
            f'Q {inner+1*sign} {by-14} {inner+1*sign} {by-3} '
            f'Q {bx+4*sign} {by+15} {outer} {by+20}', INK)
    yy, xx = np.ogrid[:SIZE[1], :SIZE[0]]
    amount = np.zeros(SIZE[::-1])
    for x, y in cfg['blush']:
        amount += np.exp(-2.5 * (((xx-x)/34)**2 + ((yy-y)/20)**2))
    blush = Image.new('RGBA', SIZE, (252, 113, 127))
    blush.putalpha(Image.fromarray(np.uint8(np.minimum(255, amount * 83)), 'L'))
    layers['blush'] = blush
    return layers


def selected_layers(blink=False, mouth='smile', brow='neutral', flush=False):
    eyes = [f'lid-{side}' for side in SIDES] if blink else EYE_PARTS[:-2]
    return set([*BODY, *eyes, *(f'brow-{side}-{brow}' for side in SIDES),
                f'mouth-{mouth}', 'hair-front', *(['blush'] if flush else [])])


def composite(layers, metadata, *, tilt=0, wave=0, foreground_hand=False,
              look=(0, 0), stride=0, **expression):
    selected = selected_layers(**expression)
    pivots = metadata['pivots']
    frame = blank()
    head = blank()
    head_stack = {'head', *metadata['children']['head']} - {'hair-back'}
    order = [*(name for name in ORDER if name != 'arm-r'), 'arm-r'] if foreground_hand else ORDER
    for name in order:
        if name not in selected:
            continue
        layer = layers[name]
        if name.startswith('pupil-') and look != (0, 0):
            eye = metadata['eyes'][name[-1]]
            dx, dy = (direction * limit for direction, limit in zip(look, eye['travel']))
            layer = layer.transform(SIZE, Image.Transform.AFFINE, (1, 0, -dx, 0, 1, -dy))
        if tilt and name in head_stack:
            head.alpha_composite(layer)
            if name == 'hair-front':
                frame.alpha_composite(head.rotate(tilt, Image.Resampling.BICUBIC, center=tuple(pivots['head'])))
            continue
        if tilt and name == 'hair-back':
            layer = layer.rotate(tilt, Image.Resampling.BICUBIC, center=tuple(pivots['head']))
        if wave and name == 'arm-r':
            layer = layer.rotate(wave, Image.Resampling.BICUBIC, center=tuple(pivots[name]))
        if stride and name in ('leg-r', 'leg-l'):
            angle = stride if name == 'leg-r' else -stride
            layer = layer.rotate(angle, Image.Resampling.BICUBIC, center=tuple(pivots[name]))
        frame.alpha_composite(layer)
    return frame


def make_metadata(config):
    joint = config['head_joint']
    return {
        'canvas': list(SIZE),
        'order': ORDER,
        'pivots': {'head': joint, 'hair-front': joint, 'hair-back': joint,
                   **{f'arm-{side}': config['arm_joints'][side] for side in SIDES},
                   **{f'leg-{side}': config['leg_joints'][side] for side in SIDES},
                   'torso': config['torso_joint']},
        'eyes': {side: {'center': config['eye_centers'][side], 'travel': config['eye_travel'][side]}
                 for side in SIDES},
        'children': {'torso': ['leg-l', 'leg-r', 'arm-l', 'arm-r', 'head'],
                     'head': ['hair-back', *FACE, 'hair-front']},
        'default': [name for name in ORDER if name in selected_layers()],
    }


def compare(stand, frame, output):
    """Write a 4x-amplified premultiplied difference over neutral gray."""
    bg = Image.new('RGBA', SIZE, (229, 223, 216, 255))
    ref = Image.alpha_composite(bg, stand).convert('RGB')
    out = Image.alpha_composite(bg, frame).convert('RGB')
    difference = ImageChops.difference(ref, out)
    difference.point(lambda level: min(level * 4, 255)).save(output)
    pixels = np.asarray(difference).max(axis=2)
    foreground = np.asarray(stand.getchannel('A')) > 24
    return {
        'foreground_max_channel_mae': round(float(pixels[foreground].mean()), 3),
        'foreground_within_5_percent': round(float((pixels[foreground] <= 5).mean() * 100), 3),
        'silhouette_px_at_alpha_128': int(np.count_nonzero(
            (np.asarray(stand.getchannel('A')) >= 128) != (np.asarray(frame.getchannel('A')) >= 128))),
    }


def contact_sheet(char, stand, layers, metadata, output):
    cases = [
        ('Shipped stand', stand, None), ('Default composite', {}, None),
        ('Head +10°', {'tilt': 10}, None), ('Head −10°', {'tilt': -10}, None),
        ('Right arm 120°', {'wave': -120, 'foreground_hand': True}, None), ('Blink', {'blink': True}, None),
        ('Look left', {'look': (-1, 0)}, None), ('Look right', {'look': (1, 0)}, None),
        ('Look up', {'look': (0, -1)}, None), ('Look down', {'look': (0, 1)}, None),
        ('Up left', {'look': (-1, -1)}, None), ('Down right', {'look': (1, 1)}, None),
        *[(mouth.capitalize(), {'mouth': mouth}, mouth) for mouth in MOUTHS],
        ('Angry brows', {'brow': 'angry', 'mouth': 'flat'}, True),
        ('Sad brows', {'brow': 'sad', 'mouth': 'frown'}, True),
        ('Blush', {'flush': True}, True),
        ('Up right', {'look': (1, -1)}, True), ('Down left', {'look': (-1, 1)}, True),
        ('Wave behind head', {'wave': -120}, None), ('Legs ±10°', {'stride': -10}, None),
    ]
    cols, tw, th = 6, 218, 302
    sheet = Image.new('RGB', (cols*tw, 47 + ((len(cases)+cols-1)//cols)*th), '#efebe8')
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.truetype('arial.ttf', 15)
    draw.text((14, 13), f'{char.capitalize()} rig · stand, movement and expression', fill='#51332b',
              font=ImageFont.truetype('arial.ttf', 24))
    for i, (label, case, portrait) in enumerate(cases):
        x, y = i % cols * tw, 47 + i // cols * th
        draw.rounded_rectangle((x+4, y+3, x+tw-5, y+th-5), radius=7, fill='#faf7f4')
        draw.text((x+12, y+10), label, font=font, fill='#51332b')
        frame = case.copy() if isinstance(case, Image.Image) else composite(layers, metadata, **case)
        if portrait:
            cx, cy = metadata['pivots']['head']
            frame = frame.crop((cx-240, cy-367, cx+240, cy+18))
        frame.thumbnail((tw-14, th-31), Image.Resampling.LANCZOS)
        offset = (x + (tw-frame.width)//2, y + 28 + (th-32-frame.height)//2)
        sheet.paste(frame, offset, frame)
    sheet.save(output)


def run(char, work, install):
    config = CHARACTERS[char]
    prefix = f'rig-{char}'
    stand = Image.open(ART / f'chibi-{char}-stand.webp').convert('RGBA')
    source = np.array(stand)
    owner = source_owners(config)
    clean, marks = face_backing(source, owner, config)
    sheet = Image.open(work / f'{char}-body-generated.png')
    layers = body_layers(source, clean, owner, config, sheet)
    layers.update(cut_eyes(source, clean, marks, config))
    for name, region in marks.items():
        if not name.startswith('eye-white'):
            layers[name] = recover_mark(source, clean, region)
    layers.update(variants(config, Image.open(work / f'{char}-face-generated.png'), EXPRESSION_SHEETS[char]))
    if 'right_brow' in config and (not layers['brow-r-neutral'].getbbox() or
                                   layers['brow-r-neutral'].getbbox()[2] - layers['brow-r-neutral'].getbbox()[0] < 20):
        case = layers['brow-l-neutral']
        brow = ImageOps.mirror(case.crop(case.getbbox()))
        x, y, w, h = config['right_brow']
        recovered = place(brow, (x, y), w, h)
        # Restore only the occluded region. The visible stand pixels stay exact.
        recovered_pixels = np.array(recovered)
        recovered_pixels[owner != 'hair-front'] = 0
        layers['brow-r-neutral'] = Image.alpha_composite(Image.fromarray(recovered_pixels), layers['brow-r-neutral'])
    metadata = make_metadata(config)
    assert set(layers) == set(ORDER)
    written = {}
    if install:
        (ART / 'rig').mkdir(exist_ok=True)
    for name in ORDER:
        layer = layers[name]
        if layer.size != SIZE or layer.mode != 'RGBA' or not layer.getbbox():
            raise ValueError(f'Invalid layer {name}')
        layer.save(work / f'{prefix}-{name}.png')
        if install:
            path = ART / 'rig' / f'{prefix}-{name}.webp'
            layer.save(path, quality=92, alpha_quality=100, method=6)
            written[name] = Image.open(path).convert('RGBA')
    if install:
        (ART / 'rig' / f'{prefix}.json').write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
    (work / f'{prefix}.json').write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
    frame = composite(layers, metadata)
    preview_dir = ART if install else work
    frame.save(preview_dir / f'{prefix}-composite.png')
    metrics = compare(stand, frame, preview_dir / f'{prefix}-diff.png')
    contact_sheet(char, stand, written or layers, metadata, work / f'{prefix}-poses.png')
    if written:
        encoded = composite(written, metadata)
        metrics['webp'] = compare(stand, encoded, work / f'{prefix}-webp-diff.png')
    print(json.dumps(metrics, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('character', choices=CHARACTERS)
    parser.add_argument('work', type=Path)
    parser.add_argument('--install', action='store_true', help='Write the WebP layers and adjacent stand comparison')
    args = parser.parse_args()
    run(args.character, args.work, args.install)
