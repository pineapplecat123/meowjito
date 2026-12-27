extends IFItemChip
class_name IFCardChip
static func create(item_or_id: Variant, mode: String = "slot", catalog: InfiniteFirepowerCatalog = null) -> IFItemChip:
	var chip := IFCardChip.new()
	chip.setup(item_or_id, mode, catalog)
	return chip
