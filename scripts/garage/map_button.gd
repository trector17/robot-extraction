class_name MapButton
extends Button
## The MAP button beside LINK IN. Click cycles the unlocked maps; hovering it
## shows the full map card (sketch, zone loot, fee, hazard, forecast, ladder)
## as a tooltip. Tyler 12/21: that card used to sit permanently under the
## stash on the Build tab and made scrolling the inventory hard, so it now
## only exists while you hover.

var map_id: String = ""


func _make_custom_tooltip(_for_text: String) -> Object:
	return make_card()


## A fresh, read-only MapCard for the map this button points at.
func make_card() -> MapCard:
	var card := MapCard.new()
	card.custom_minimum_size = Vector2(430, 0)
	card.show_map(map_id if map_id != "" else GameState.current_deploy_map())
	card.prev_button.visible = false   # a tooltip can't be clicked; the button cycles
	card.next_button.visible = false
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return card
