name = "Don't Starve Access"
description = "Accessibility for blind and low vision players"
author = "Sam Kacer"
version = "0.4.0"
forumthread = ""

api_version = 6

dont_starve_compatible = true
reign_of_giants_compatible = true
shipwrecked_compatible = true
hamlet_compatible = true
dst_compatible = false

all_clients_require_mod = false
client_only_mod = true

local function toggle_option(conf)
	local name = conf.name
	local label = conf.label
	return {
		name = name,
		label = label,
		options = {
			{ description = "Enabled (Default)", data = true },
			{ description = "Disabled", data = false },
		},
		default = true,
	}
end

local function report_stat_periodic_option(stat)
	local id = stat.id
	local label = stat.label
	return toggle_option({ name = "report_" .. id .. "_periodic", label = label })
end

local function report_stat_periodic_interval_option(stat)
	local id = stat.id
	local label = stat.label
	return {
		name = "report_" .. id .. "_periodic_interval",
		label = label,
		options = {
			{ description = "5%", data = 5 },
			{ description = "10% (Default)", data = 10 },
			{ description = "20%", data = 20 },
			{ description = "25%", data = 25 },
		},
		default = 10,
	}
end

configuration_options = {
	report_stat_periodic_option({
		id = "health",
		label = "Report Periodic Health Changes (e.g. Starvation, Cold, Fire)",
	}),
	report_stat_periodic_interval_option({ id = "health", label = "Interval of Periodic Health Change Announcements" }),
	report_stat_periodic_option({
		id = "sanity",
		label = "Report Periodic Sanity Changes (e.g. passive sanity drain)",
	}),
	report_stat_periodic_interval_option({ id = "sanity", label = "Interval of Periodic Sanity Change Announcements" }),
	report_stat_periodic_option({
		id = "hunger",
		label = "Report Periodic Hunger Changes (e.g. passive hunger drain)",
	}),
	report_stat_periodic_interval_option({
		id = "hunger",
		label = "Interval of Periodic Hunger Change Announcements",
	}),
	toggle_option({ name = "ping_controller_target", label = "Play ping sound for action button target" }),
	toggle_option({ name = "prefer_active_sonar_action_target", label = "Prefer targetting nearby active sonar items" }),
}
