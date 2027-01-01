from calibre.customize import InterfaceActionBase

class CompactControls(InterfaceActionBase):
    name = 'Compact Library Controls'
    description = 'Simplify the menu bar, toolbar and search row and hide the status bar. Toggle in All actions or with Command-Option-Shift-K.'
    author = 'Local'
    supported_platforms = ['osx']
    version = (1, 7, 0)
    minimum_calibre_version = (9, 21, 0)
    actual_plugin = 'calibre_plugins.compact_library_controls.action:CompactAction'
