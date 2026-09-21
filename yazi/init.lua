require("relative-motions"):setup({
	show_numbers = "relative_absolute",
	show_motion = true,
	only_motions = false,
})

require("gvfs"):setup({})

require("session"):setup({
	sync_yanked = true,
})
