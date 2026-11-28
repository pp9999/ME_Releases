SM:AddTab("General Settings")
SM:Checkbox("Use familiar?", "useFamiliar", false)
SM:Dropdown("Familiar", "familiarName", {"War tortoise", "Pack yak", "Spirit terrorbird", "Bull ant"}, "War tortoise")

SM:AddTab("Timer Settings")
SM:Checkbox("Enable Timer", "enableTimer", false)
SM:Checkbox("Enable Random Time", "enableRandomTime", false)
SM:NumberInput("Min Timer (minutes)", "minTimerMinutes", 60, 1, 1440)
SM:NumberInput("Max Timer (minutes)", "maxTimerMinutes", 120, 1, 1440)
