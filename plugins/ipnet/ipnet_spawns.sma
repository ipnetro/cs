/*
 * IP-NET Spawns 1.0
 * Mareste hartile la 32 de jucatori: daca o echipa are mai putin de 16 locuri de
 * spawn, adauga restul langa cele existente. Hartile cu destule locuri raman neatinse.
 * Fisierul hartii (.bsp) nu se modifica, deci jucatorii nu descarca nimic.
 *
 * Un loc nou e acceptat doar daca:
 *  - se poate ajunge la el in linie dreapta de la un spawn existent (nu e dupa zid)
 *  - are podea sub el, la acelasi nivel, si nu e in apa
 *  - e la cel putin 70 de unitati de orice alt spawn (jocul cere 64 liber)
 *  - ramane in zona de cumparat, daca spawn-ul de langa el e in ea
 *
 * Cvar: ipnet_spawns 32  = pentru cati jucatori (0 = oprit); se aplica la schimbarea hartii
 * Comanda admin: amx_spawns  (cate locuri are harta)
 * Log: addons/amxmodx/logs, linia "[IP-NET Spawns]"
 *
 * Necesita ReAPI + ReGameDLL.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <reapi>

#define MAX_SPOTS 64
#define MIN_SPACING 70.0
#define MAX_STEP 40.0
#define DIRECTIONS 12

new const CLASS[2][] = { "info_player_deathmatch", "info_player_start" }

// spawn-urile ambelor echipe
new Float:g_origin[MAX_SPOTS * 2][3], Float:g_yaw[MAX_SPOTS * 2], g_team[MAX_SPOTS * 2]
new g_num, g_count[2], g_original[2]

public plugin_init()
{
	register_plugin("IP-NET Spawns", "1.0", "IP-NET")
	new pSlots = register_cvar("ipnet_spawns", "32")
	register_concmd("amx_spawns", "cmd_spawns", ADMIN_MAP, "- cate locuri de spawn are harta")

	load_spawns(0)
	load_spawns(1)
	g_original = g_count

	// server.cfg nu e citit inca la prima harta, deci limita reala e maxplayers
	new need = min(get_pcvar_num(pSlots), MaxClients) / 2
	add_spawns(0, need)
	add_spawns(1, need)

	if (g_count[0] == g_original[0] && g_count[1] == g_original[1] && g_count[0] >= need && g_count[1] >= need) return

	new map[64]
	get_mapname(map, charsmax(map))
	log_amx("[IP-NET Spawns] %s: T %d -> %d, CT %d -> %d%s", map, g_original[0], g_count[0], g_original[1], g_count[1],
		(g_count[0] < need || g_count[1] < need) ? " (nu mai e loc pentru toti)" : "")
}

load_spawns(team)
{
	new ent = -1
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", CLASS[team])) > 0)
	{
		if (g_num >= sizeof g_origin) return
		new Float:angles[3]
		pev(ent, pev_origin, g_origin[g_num])
		pev(ent, pev_angles, angles)
		g_yaw[g_num] = angles[1]
		g_team[g_num] = team
		g_num++
		g_count[team]++
	}
}

add_spawns(team, need)
{
	if (!g_count[team]) return // harta fara aceasta echipa

	// cercuri tot mai mari in jurul fiecarui spawn; cele noi devin si ele punct de plecare
	new bool:added = true
	while (added && g_count[team] < need)
	{
		added = false
		new last = g_num
		for (new Float:dist = 72.0; dist <= 192.0 && g_count[team] < need; dist += 24.0)
		{
			for (new i = 0; i < last && g_count[team] < need; i++)
			{
				if (g_team[i] != team) continue
				for (new d = 0; d < DIRECTIONS && g_count[team] < need; d++)
				{
					if (try_spot(i, dist, g_yaw[i] + 360.0 / DIRECTIONS * d)) added = true
				}
			}
		}
	}
}

bool:try_spot(src, Float:dist, Float:yaw)
{
	if (g_num >= sizeof g_origin) return false

	new Float:start[3], Float:end[3], Float:down[3], Float:normal[3], Float:frac
	start = g_origin[src]
	start[2] += 10.0
	end = start
	end[0] += dist * floatcos(yaw, degrees)
	end[1] += dist * floatsin(yaw, degrees)

	// drum liber pentru un jucator in picioare
	engfunc(EngFunc_TraceHull, start, end, IGNORE_MONSTERS, HULL_HUMAN, 0, 0)
	if (get_tr2(0, TR_StartSolid) || get_tr2(0, TR_AllSolid)) return false
	get_tr2(0, TR_flFraction, frac)
	if (frac < 1.0) return false

	// podea la acelasi nivel
	down = end
	down[2] -= 10.0 + MAX_STEP + 36.0
	engfunc(EngFunc_TraceHull, end, down, IGNORE_MONSTERS, HULL_HUMAN, 0, 0)
	if (get_tr2(0, TR_StartSolid) || get_tr2(0, TR_AllSolid)) return false
	get_tr2(0, TR_flFraction, frac)
	if (frac >= 1.0) return false
	get_tr2(0, TR_vecPlaneNormal, normal)
	if (normal[2] < 0.7) return false
	get_tr2(0, TR_vecEndPos, end)
	end[2] += 1.0

	if (engfunc(EngFunc_PointContents, end) != CONTENTS_EMPTY) return false
	down = end
	down[2] -= 34.0
	if (engfunc(EngFunc_PointContents, down) != CONTENTS_EMPTY) return false

	for (new i = 0; i < g_num; i++)
	{
		if (get_distance_f(end, g_origin[i]) < MIN_SPACING) return false
	}
	if (in_buyzone(g_origin[src]) && !in_buyzone(end)) return false

	return create_spawn(g_team[src], end, g_yaw[src])
}

bool:in_buyzone(const Float:origin[3])
{
	new ent = -1
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "func_buyzone")) > 0)
	{
		engfunc(EngFunc_TraceModel, origin, origin, HULL_POINT, ent, 0)
		if (get_tr2(0, TR_StartSolid)) return true
	}
	return false
}

bool:create_spawn(team, const Float:origin[3], Float:yaw)
{
	// "true" = jocul cauta spawn-urile in tabela lui de clase, altfel nu le-ar vedea
	new ent = rg_create_entity(CLASS[team], true)
	if (!ent || is_nullent(ent)) return false

	new Float:angles[3]
	angles[1] = yaw
	set_pev(ent, pev_angles, angles)
	engfunc(EngFunc_SetOrigin, ent, origin)

	g_origin[g_num] = origin
	g_yaw[g_num] = yaw
	g_team[g_num] = team
	g_num++
	g_count[team]++
	return true
}

public cmd_spawns(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED
	console_print(id, "[IP-NET Spawns] T: %d (original %d) | CT: %d (original %d)", g_count[0], g_original[0], g_count[1], g_original[1])
	return PLUGIN_HANDLED
}
