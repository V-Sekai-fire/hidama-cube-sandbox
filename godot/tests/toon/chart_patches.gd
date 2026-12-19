# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
# The 24 patches of the ColorChecker Classic as sRGB bytes, in chart order (row by row from the dark skin patch; the
# bottom row is the grey ramp, white to black). The commonly used sRGB renditions; a real chart's measured values differ
# a little, which does not matter here: the chart is a fixed set of 24 targets that both renderers see.

const NAMES := [
	"dark skin", "light skin", "blue sky", "foliage", "blue flower", "bluish green",
	"orange", "purplish blue", "moderate red", "purple", "yellow green", "orange yellow",
	"blue", "green", "red", "yellow", "magenta", "cyan",
	"white", "neutral 8", "neutral 6.5", "neutral 5", "neutral 3.5", "black",
]

const SRGB := [
	Vector3(115, 82, 68), Vector3(194, 150, 130), Vector3(98, 122, 157), Vector3(87, 108, 67), Vector3(133, 128, 177), Vector3(103, 189, 170),
	Vector3(214, 126, 44), Vector3(80, 91, 166), Vector3(193, 90, 99), Vector3(94, 60, 108), Vector3(157, 188, 64), Vector3(224, 163, 46),
	Vector3(56, 61, 150), Vector3(70, 148, 73), Vector3(175, 54, 60), Vector3(231, 199, 31), Vector3(187, 86, 149), Vector3(8, 133, 161),
	Vector3(243, 243, 242), Vector3(200, 200, 200), Vector3(160, 160, 160), Vector3(122, 122, 121), Vector3(85, 85, 85), Vector3(52, 52, 52),
]
