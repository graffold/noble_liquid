# Menu Visibility Bot - CLEAN

Self-test: old ColorDialog (no scroll) caught, warning label over buttons caught, old hop scale picker (no MenuStack) caught

2026-11-10 06:20 - 121 s - layout 1280x720 gates, smaller sizes are tight-fit warnings

Rerun: ``Godot_v4.6.2-stable_win64_console.exe --headless --path . -s res://tools/menu_vis_bot.gd [-- only=<name>] [-- nopress]``

## 1280x720 - 0 offender(s), 69 menus, 1039 checks

Clean.

<details><summary>menus checked</summary>

- ok computer_menu - 85 step(s)
- ok brewers_screen - 2 step(s)
- ok staff_screen - 3 step(s)
- ok hiring_screen - 2 step(s)
- ok planner_screen - 4 step(s)
- ok research_screen - 3 step(s)
- ok recipe_creation - 7 step(s)
- ok glass_storage_menu - 1 step(s)
- ok brewhouse_menu - 5 step(s)
- ok bookkeeping_screen - 1 step(s)
- ok auctions_screen - 1 step(s)
- ok social_media_screen - 23 step(s)
- ok skill_tree_screen - 3 step(s)
- ok skill_tree_map_screen - 8 step(s)
- ok brew_town_screen - 2 step(s)
- ok day_report_screen - 1 step(s)
- ok brewery_naming_prompt - 42 step(s)
- ok gauge_style_panel - 171 step(s)
- ok ticket_viewer - 1 step(s)
- ok invoice_book - 1 step(s)
- ok character_creator - 10 step(s)
- ok color_dialog - 47 step(s)
- ok livery_editor (logo) - 111 step(s)
- ok livery_editor (label) - 114 step(s)
- ok virtual_keyboard - 41 step(s)
- ok pallet_stack_view (loader) - 20 step(s)
- ok delivery_phone - 1 step(s)
- ok pause menu (on foot) - 1 step(s)
- ok taproom sign: Open the Taproom? - 5 step(s)
- ok main: TransferPanelInteraction - 5 step(s)
- ok main: BrewhouseInteraction - 5 step(s)
- ok main: VesselInteraction - 5 step(s)
- ok main: VesselInteraction - 7 step(s)
- ok main: GrainScaleInteraction - 5 step(s)
- ok main: MaltStagingInteraction - 5 step(s)
- ok main: ComputerSeat - 84 step(s)
- ok main: RadioSeat - 5 step(s)
- ok main: InteractArea - 5 step(s)
- ok main: Interaction - 13 step(s)
- ok main: Interaction - 13 step(s)
- ok main: FermentorInteraction - 15 step(s)
- ok main: FermentorInteraction - 15 step(s)
- ok main: BrightTankInteraction - 15 step(s)
- ok main: BrightTankInteraction - 15 step(s)
- ok main: DEFilterInteraction - 5 step(s)
- ok main: Bottler - 11 step(s)
- ok main: CanLine - 11 step(s)
- ok main: SwingPanelA - 5 step(s)
- ok main: SwingPanelB - 5 step(s)
- ok main: KegStorageManager - 3 step(s)
- ok main: KegPalletStation1 - 13 step(s)
- ok main: KegPalletStation2 - 10 step(s)
- ok main: PumpInteraction - 1 step(s)
- ok main: HopScaleInteraction - 5 step(s)
- ok main: HopStagingInteraction - 5 step(s)
- ok main: YeastKegInteraction - 3 step(s)
- ok main: Interact - 5 step(s)
- ok main: InteractArea - 5 step(s)
- ok outside: SiloYard - 7 step(s)
- ok malt_house: MaltingLine - 1 step(s)
- ok malt_house: MaltingLineKiln - 1 step(s)
- ok malt_house: FlakingLine - 1 step(s)
- ok pelletizer: PelletizerLine - 2 step(s)
- ok pelletizer: KilnStation - 1 step(s)
- ok pelletizer: MillStation - 1 step(s)
- ok pelletizer: PressStation - 1 step(s)
- ok pelletizer: ExtractStation - 4 step(s)
- ok qa_lab: Line - 4 step(s)
- ok qa_lab: Line - 1 step(s)

</details>

## 1024x600 (tight fit, informational) - 35 offender(s), 69 menus, 1041 checks

### social_media_screen  (`res://scripts/ui/social_media_screen.gd`)

- **OFF-SCREEN** ScrollContainer (@ScrollContainer@24840) - 35 px off the bottom
  - node: `Main/@CanvasLayer@24825/@PanelContainer@24827/@VBoxContainer@24828/@HBoxContainer@24835/@VBoxContainer@24836/@ScrollContainer@24840`  (script `social_media_screen.gd`)
  - rect (40,111 280x524) vs viewport (0,0 1024x600) - after: press 'Dropping Friday (countdown)'
- **OFF-SCREEN** ScrollContainer (@ScrollContainer@24916) - 35 px off the bottom
  - node: `Main/@CanvasLayer@24825/@PanelContainer@24827/@VBoxContainer@24828/@HBoxContainer@24835/@VBoxContainer@24899/@ScrollContainer@24916`  (script `social_media_screen.gd`)
  - rect (672,485 312x150) vs viewport (0,0 1024x600) - after: press 'Dropping Friday (countdown)'

### skill_tree_map_screen  (`res://scripts/ui/skill_tree_map_screen.gd`)

- **OFF-SCREEN** Button 'Taproom' - 14 px off the bottom
  - node: `Main/@CanvasLayer@25399/@PanelContainer@25401/@VBoxContainer@25402/@HBoxContainer@25412/@Control@25413/@Control@25414/@Button@25424`  (script `skill_tree_hub_view.gd`)
  - rect (428,554 168x60) vs viewport (0,0 1024x600) - after: open

### day_report_screen  (`res://scripts/ui/day_report_screen.gd`)

- **OFF-SCREEN** Button 'Sleep  😴' - 20 px off the bottom
  - node: `Main/@CanvasLayer@25503/@PanelContainer@25505/@VBoxContainer@25506/@HBoxContainer@25530/@Button@25531`  (script `day_report_screen.gd`)
  - rect (422,576 180x44) vs viewport (0,0 1024x600) - after: open

### gauge_style_panel  (`res://scripts/ui/gauge_style_panel.gd`)

- **OFF-SCREEN** OptionButton 'Brewery Logo' - 92 px off the top
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25957/@OptionButton@25967`  (script `gauge_style_panel.gd`)
  - rect (474,-92 284x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** HSlider (@HSlider@25969) - 23 px off the top
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25957/@HSlider@25969`  (script `gauge_style_panel.gd`)
  - rect (474,-23 284x24) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Auto' - 92 px off the top
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26000`  (script `gauge_style_panel.gd`)
  - rect (782,-92 52x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'White' - 92 px off the top
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26001`  (script `gauge_style_panel.gd`)
  - rect (840,-92 34x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Ice' - 92 px off the top
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26002`  (script `gauge_style_panel.gd`)
  - rect (880,-92 34x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Toxic' - 92 px off the top
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26003`  (script `gauge_style_panel.gd`)
  - rect (920,-92 34x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Purple' - 92 px off the top
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26004`  (script `gauge_style_panel.gd`)
  - rect (960,-92 34x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Amber' - 92 px off the top, 10 px off the right
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26005`  (script `gauge_style_panel.gd`)
  - rect (1000,-92 34x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Black' - 92 px off the top, 50 px off the right
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26006`  (script `gauge_style_panel.gd`)
  - rect (1040,-92 34x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Custom colour' - 92 px off the top, 100 px off the right
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@HBoxContainer@25999/@Button@26007`  (script `color_swatch_button.gd`)
  - rect (1080,-92 44x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** OptionButton 'Classic' - 23 px off the top, 100 px off the right
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@OptionButton@26017`  (script `gauge_style_panel.gd`)
  - rect (782,-23 342x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** OptionButton 'Normal' - 100 px off the right
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@OptionButton@26027`  (script `gauge_style_panel.gd`)
  - rect (782,46 342x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** OptionButton 'MPH' - 100 px off the right
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@OptionButton@26037`  (script `gauge_style_panel.gd`)
  - rect (782,115 342x31) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** OptionButton 'Auto (fits the car)' - 100 px off the right
  - node: `Main/@Control@25947/@CenterContainer@25949/@PanelContainer@25950/@MarginContainer@25951/@VBoxContainer@25952/@HBoxContainer@25954/@VBoxContainer@25997/@OptionButton@26047`  (script `gauge_style_panel.gd`)
  - rect (782,184 342x31) vs viewport (0,0 1024x600) - after: open

### character_creator  (`res://scenes/character_creator.tscn`)

- **OFF-SCREEN** Button 'Fabric' - 10 px off the right
  - node: `Main/CharacterCreator/@MarginContainer@26551/@VBoxContainer@26552/@HBoxContainer@26555/@VBoxContainer@26569/@HBoxContainer@26570/@Button@26578`  (script `character_creator.gd`)
  - rect (951,37 83x34) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** ScrollContainer (@ScrollContainer@26581) - 10 px off the right
  - node: `Main/CharacterCreator/@MarginContainer@26551/@VBoxContainer@26552/@HBoxContainer@26555/@VBoxContainer@26569/@ScrollContainer@26581`  (script `character_creator.gd`)
  - rect (334,89 700x269) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Open the brewery  →' - 10 px off the right
  - node: `Main/CharacterCreator/@MarginContainer@26551/@VBoxContainer@26552/@HBoxContainer@26583/@Button@26586`  (script `character_creator.gd`)
  - rect (794,370 240x48) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Outfit' - 9 px off the right
  - node: `Main/CharacterCreator/@MarginContainer@26551/@VBoxContainer@26552/@HBoxContainer@26555/@VBoxContainer@26569/@HBoxContainer@26570/@Button@26577`  (script `character_creator.gd`)
  - rect (938,37 95x34) vs viewport (0,0 1024x600) - after: press 'Colour'

### pallet_stack_view (loader)  (`res://scripts/ui/pallet_stack_view.gd`)

- **OFF-SCREEN** Button 'Clear' - 30 px off the bottom
  - node: `Main/@CanvasLayer@35225/@SubViewportContainer@35226/@SubViewport@35227/@Node3D@35228/@CanvasLayer@35240/@Button@35266`  (script `pallet_stack_view.gd`)
  - rect (24,598 124x32) vs viewport (0,0 1024x600) - after: open
- **OFF-SCREEN** Button 'Cancel' - 30 px off the bottom
  - node: `Main/@CanvasLayer@35225/@SubViewportContainer@35226/@SubViewport@35227/@Node3D@35228/@CanvasLayer@35240/@Button@35267`  (script `pallet_stack_view.gd`)
  - rect (156,598 124x32) vs viewport (0,0 1024x600) - after: open

### main: Interaction  (`res://scripts/crafting/crafting_station_ui.gd`)

- **OFF-SCREEN** ScrollContainer (@ScrollContainer@37960) - 30 px off the bottom
  - node: `Main/CraftingStationPanel/@PanelContainer@37954/@VBoxContainer@37955/@ScrollContainer@37960`  (script `main_scene.gd`)
  - rect (232,25 560x605) vs viewport (0,0 1024x600) - after: press 'Use'
- **OFF-SCREEN** ScrollContainer (@ScrollContainer@38011) - 30 px off the bottom
  - node: `Main/CraftingStationPanel/@PanelContainer@38005/@VBoxContainer@38006/@ScrollContainer@38011`  (script `main_scene.gd`)
  - rect (232,25 560x605) vs viewport (0,0 1024x600) - after: press 'Use'
- **OFF-SCREEN** ScrollContainer (@ScrollContainer@38069) - 30 px off the bottom
  - node: `Main/CraftingStationPanel/@PanelContainer@38063/@VBoxContainer@38064/@ScrollContainer@38069`  (script `main_scene.gd`)
  - rect (232,25 560x605) vs viewport (0,0 1024x600) - after: press 'Use'
- **OFF-SCREEN** ScrollContainer (@ScrollContainer@38120) - 30 px off the bottom
  - node: `Main/CraftingStationPanel/@PanelContainer@38114/@VBoxContainer@38115/@ScrollContainer@38120`  (script `main_scene.gd`)
  - rect (232,25 560x605) vs viewport (0,0 1024x600) - after: press 'Use'

### main: FermentorInteraction  (`res://scripts/brewing/fermentor_interaction.gd`)

- **OFF-SCREEN** Button 'Connect Tanks ▸' - 15 px off the bottom
  - node: `Main/PartsBuilder3D/MainHBox/UIPanel/@VBoxContainer@38328/@Button@38349`  (script `parts_builder_3d.gd`)
  - rect (682,581 332x34) vs viewport (0,0 1024x600) - after: press 'Connect Tanks (Plumbing)'
- **OFF-SCREEN** Button 'Top-Down View' - 55 px off the bottom
  - node: `Main/PartsBuilder3D/MainHBox/UIPanel/@VBoxContainer@38328/@Button@38350`  (script `parts_builder_3d.gd`)
  - rect (682,621 332x34) vs viewport (0,0 1024x600) - after: press 'Connect Tanks (Plumbing)'
- **OFF-SCREEN** Button 'Undo Last' - 107 px off the bottom
  - node: `Main/PartsBuilder3D/MainHBox/UIPanel/@VBoxContainer@38328/@HBoxContainer@38352/@Button@38353`  (script `parts_builder_3d.gd`)
  - rect (697,671 90x36) vs viewport (0,0 1024x600) - after: press 'Connect Tanks (Plumbing)'
- **OFF-SCREEN** Button 'Confirm Build' - 107 px off the bottom
  - node: `Main/PartsBuilder3D/MainHBox/UIPanel/@VBoxContainer@38328/@HBoxContainer@38352/@Button@38354`  (script `parts_builder_3d.gd`)
  - rect (795,671 115x36) vs viewport (0,0 1024x600) - after: press 'Connect Tanks (Plumbing)'
- **OFF-SCREEN** Button 'Cancel' - 107 px off the bottom
  - node: `Main/PartsBuilder3D/MainHBox/UIPanel/@VBoxContainer@38328/@HBoxContainer@38352/@Button@38355`  (script `parts_builder_3d.gd`)
  - rect (918,671 80x36) vs viewport (0,0 1024x600) - after: press 'Connect Tanks (Plumbing)'

### main: Bottler  (`res://scripts/brewing/packaging_line.gd`)

- **OFF-SCREEN** Button 'Close' - 38 px off the bottom
  - node: `Main/PackagingLineMenu/@PanelContainer@40658/@VBoxContainer@40659/@Button@40689`  (script `main_scene.gd`)
  - rect (312,604 400x34) vs viewport (0,0 1024x600) - after: open

### pelletizer: ExtractStation  (`res://scripts/malting/extract_station.gd`)

- **OFF-SCREEN** ScrollContainer (@ScrollContainer@43776) - 10 px off the top, 10 px off the bottom
  - node: `Pelletizer/HopExtractPanel/@ScrollContainer@43776`  (script `pelletizer_scene.gd`)
  - rect (222,-10 580x620) vs viewport (0,0 1024x600) - after: open

<details><summary>menus checked</summary>

- ok computer_menu - 85 step(s)
- ok brewers_screen - 2 step(s)
- ok staff_screen - 3 step(s)
- ok hiring_screen - 2 step(s)
- ok planner_screen - 4 step(s)
- ok research_screen - 3 step(s)
- ok recipe_creation - 7 step(s)
- ok glass_storage_menu - 1 step(s)
- ok brewhouse_menu - 5 step(s)
- ok bookkeeping_screen - 1 step(s)
- ok auctions_screen - 1 step(s)
- **2** social_media_screen - 23 step(s)
- ok skill_tree_screen - 3 step(s)
- **1** skill_tree_map_screen - 8 step(s)
- ok brew_town_screen - 2 step(s)
- **1** day_report_screen - 1 step(s)
- ok brewery_naming_prompt - 42 step(s)
- **14** gauge_style_panel - 171 step(s)
- ok ticket_viewer - 1 step(s)
- ok invoice_book - 1 step(s)
- **4** character_creator - 10 step(s)
- ok color_dialog - 47 step(s)
- ok livery_editor (logo) - 111 step(s)
- ok livery_editor (label) - 114 step(s)
- ok virtual_keyboard - 41 step(s)
- **2** pallet_stack_view (loader) - 20 step(s)
- ok delivery_phone - 1 step(s)
- ok pause menu (on foot) - 1 step(s)
- ok taproom sign: Open the Taproom? - 5 step(s)
- ok main: TransferPanelInteraction - 5 step(s)
- ok main: BrewhouseInteraction - 5 step(s)
- ok main: VesselInteraction - 5 step(s)
- ok main: VesselInteraction - 7 step(s)
- ok main: GrainScaleInteraction - 5 step(s)
- ok main: MaltStagingInteraction - 5 step(s)
- ok main: ComputerSeat - 84 step(s)
- ok main: RadioSeat - 5 step(s)
- ok main: InteractArea - 5 step(s)
- **2** main: Interaction - 13 step(s)
- **2** main: Interaction - 13 step(s)
- **5** main: FermentorInteraction - 15 step(s)
- ok main: FermentorInteraction - 15 step(s)
- ok main: BrightTankInteraction - 15 step(s)
- ok main: BrightTankInteraction - 15 step(s)
- ok main: DEFilterInteraction - 5 step(s)
- **1** main: Bottler - 11 step(s)
- ok main: CanLine - 11 step(s)
- ok main: SwingPanelA - 5 step(s)
- ok main: SwingPanelB - 5 step(s)
- ok main: KegStorageManager - 3 step(s)
- ok main: KegPalletStation1 - 13 step(s)
- ok main: KegPalletStation2 - 10 step(s)
- ok main: PumpInteraction - 1 step(s)
- ok main: HopScaleInteraction - 5 step(s)
- ok main: HopStagingInteraction - 5 step(s)
- ok main: YeastKegInteraction - 3 step(s)
- ok main: Interact - 5 step(s)
- ok main: InteractArea - 5 step(s)
- ok outside: SiloYard - 7 step(s)
- ok malt_house: MaltingLine - 1 step(s)
- ok malt_house: MaltingLineKiln - 1 step(s)
- ok malt_house: FlakingLine - 1 step(s)
- ok pelletizer: PelletizerLine - 2 step(s)
- ok pelletizer: KilnStation - 1 step(s)
- ok pelletizer: MillStation - 1 step(s)
- ok pelletizer: PressStation - 1 step(s)
- **1** pelletizer: ExtractStation - 4 step(s)
- ok qa_lab: Line - 6 step(s)
- ok qa_lab: Line - 1 step(s)

</details>
