require("relative-motions"):setup({
	show_numbers = "relative_absolute",
	show_motion = true,
	only_motions = false,
})

require("gvfs"):setup({
	-- Keep every saved connection selectable, including the Teleport inventory.
	which_keys = "1234567890qwertyuiopasdfghjklzxcvbnm-=[]\\;',./!@#$%^&*()_+{}|:\"<>?" .. "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
})

require("session"):setup({
	sync_yanked = true,
})
