class_name UiFont
extends RefCounted
## Minimum readable UI text size (C125, playtest 2 SCREEN-10).
##
## UI is laid out on a 1600x900 virtual canvas, so at 1280x720 everything is
## drawn at 0.8x and on 1024x768 at 0.64x. 11-12 px labels then rendered at
## 7-10 real pixels. Every shared label / button / drawn-text helper clamps
## its size through UiFont.size(), so nothing goes below MIN_SIZE virtual px.

const MIN_SIZE := 13


## `px` raised to the readable floor.
static func size(px: int) -> int:
	return maxi(px, MIN_SIZE)
