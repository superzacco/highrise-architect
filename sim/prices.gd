class_name Prices
extends RefCounted
## What customers pay: one markup for the whole store, with overrides per product.

signal changed

## 1.0 is the suggested price. Set it with set_markup().
var markup: float = StockTuning.MARKUP_DEFAULT

var _products: Dictionary[StringName, ProductDef]
## Cents per unit, for the products that don't follow the markup.
var _overrides: Dictionary[StringName, int] = {}


func _init(products: Dictionary[StringName, ProductDef]) -> void:
	_products = products


func set_markup(value: float) -> void:
	if is_nan(value):
		return
	var wanted: float = clampf(value, StockTuning.MARKUP_MIN, StockTuning.MARKUP_MAX)
	if wanted == markup:
		return
	markup = wanted
	changed.emit()


## A fixed price for one product, whatever the markup.
func set_override(product_id: StringName, cents: int) -> void:
	if not _products.has(product_id):
		return
	var wanted: int = _rounded(cents)
	if _overrides.get(product_id, -1) == wanted:
		return
	_overrides[product_id] = wanted
	changed.emit()


func clear_override(product_id: StringName) -> void:
	if _overrides.erase(product_id):
		changed.emit()


## Whether this product has its own price instead of following the markup.
func has_override(product_id: StringName) -> bool:
	return _overrides.has(product_id)


## Cents per unit, or 0 for an unknown product.
func price_of(product_id: StringName) -> int:
	var product: ProductDef = _products.get(product_id)
	if product == null:
		return 0
	if _overrides.has(product_id):
		return _overrides[product_id]
	return _rounded(product.price * markup)


func _rounded(cents: float) -> int:
	return maxi(roundi(cents / StockTuning.PRICE_STEP) * StockTuning.PRICE_STEP, StockTuning.PRICE_STEP)
