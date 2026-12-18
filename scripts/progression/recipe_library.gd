# recipe_library.gd — Autoload singleton. Register as "RecipeLibrary".
# Stores every recipe the player has saved from the Recipe Creation page.
#
# HOUSE recipes (user 12-17): the beers the brewery starts with (StarterBrands:
# Pale Never Fails, Saison Tonight) aren't the player's recipes, so they're NOT
# in `recipes` (the recipe book, brew pickers, planner…). They live in
# `house_recipes`, and only name lookups see them — get_all_recipes() /
# find_by_name() — so their kegs, cases, tap handles and labels keep their art.
extends Node

signal recipe_added(recipe: Dictionary)
signal recipe_removed(index: int)

var recipes: Array = []          # the PLAYER's recipes (see recipe_creation.gd _on_save_pressed)
var house_recipes: Array = []    # starter / house beers — looked up by name only, never listed

func add_recipe(recipe: Dictionary) -> void:
	recipes.append(recipe)
	recipe_added.emit(recipe)
	print("[RecipeLibrary] Added: ", recipe.get("name", "Unnamed"))

## A house beer: known by name (art, colour, style) but not one of the player's recipes.
func add_house_recipe(recipe: Dictionary) -> void:
	var nm: String = str(recipe.get("name", ""))
	for r in house_recipes:
		if str(r.get("name", "")) == nm:
			return
	house_recipes.append(recipe)

func is_house(beer_name: String) -> bool:
	for r in house_recipes:
		if str(r.get("name", "")) == beer_name:
			return true
	return false

func remove_recipe(index: int) -> void:
	if index >= 0 and index < recipes.size():
		recipes.remove_at(index)
		recipe_removed.emit(index)

func get_recipe(index: int) -> Dictionary:
	if index >= 0 and index < recipes.size():
		return recipes[index]
	return {}

## The player's recipe names (house beers aren't theirs).
func get_names() -> Array:
	var out = []
	for r in recipes:
		out.append(r.get("name", "Unnamed"))
	return out

## Every recipe the game knows by name — the player's AND the house beers.
## Use for lookups (label colour, livery, style). To LIST the player's recipes
## use `recipes` / get_names().
func get_all_recipes() -> Array:
	return recipes + house_recipes

func find_by_name(beer_name: String) -> Dictionary:
	for r in recipes:
		if str(r.get("name", "")) == beer_name:
			return r
	for r in house_recipes:
		if str(r.get("name", "")) == beer_name:
			return r
	return {}

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "recipes": recipes.duplicate(true), "house_recipes": house_recipes.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	recipes = data.get("recipes", [])
	house_recipes = data.get("house_recipes", [])
	# Older saves put the starter brands in the player's recipe book — move them out.
	for i in range(recipes.size() - 1, -1, -1):
		var r = recipes[i]
		if r is Dictionary and bool(r.get("starter_brand", false)):
			recipes.remove_at(i)
			add_house_recipe(r)
