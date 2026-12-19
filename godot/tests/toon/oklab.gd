# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Oklab (Björn Ottosson, 2020) from sRGB, and the Oklab colour difference ΔE_OK, reported times 100 so about 2
## is just noticeable.


static func linear_from_srgb(p_channel: float) -> float:
	return p_channel / 12.92 if p_channel <= 0.04045 else pow((p_channel + 0.055) / 1.055, 2.4)


static func srgb_from_linear(p_channel: float) -> float:
	var c := clampf(p_channel, 0.0, 1.0)
	return c * 12.92 if c <= 0.0031308 else 1.055 * pow(c, 1.0 / 2.4) - 0.055


## Linear-light sRGB to Oklab (L, a, b).
static func from_linear(p_rgb: Vector3) -> Vector3:
	var l := 0.4122214708 * p_rgb.x + 0.5363325363 * p_rgb.y + 0.0514459929 * p_rgb.z
	var m := 0.2119034982 * p_rgb.x + 0.6806995451 * p_rgb.y + 0.1073969566 * p_rgb.z
	var s := 0.0883024619 * p_rgb.x + 0.2817188376 * p_rgb.y + 0.6299787005 * p_rgb.z
	l = signf(l) * pow(absf(l), 1.0 / 3.0)
	m = signf(m) * pow(absf(m), 1.0 / 3.0)
	s = signf(s) * pow(absf(s), 1.0 / 3.0)
	return Vector3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
			1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
			0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


## Encoded sRGB (0 to 1 per channel) to Oklab.
static func from_srgb(p_rgb: Vector3) -> Vector3:
	return from_linear(Vector3(linear_from_srgb(p_rgb.x), linear_from_srgb(p_rgb.y), linear_from_srgb(p_rgb.z)))


static func difference(p_a: Vector3, p_b: Vector3) -> float:
	return (p_a - p_b).length() * 100.0
