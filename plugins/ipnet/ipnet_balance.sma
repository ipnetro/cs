/*
 * IP-NET Balance 1.0
 * Tine echipele egale (T / CT). Verifica la inceputul fiecarei runde, inainte de
 * respawn, deci nimeni nu e omorat si nimeni nu e mutat in mijlocul rundei.
 *
 *  - Adminii nu sunt mutati niciodata (dar se numara la marimea echipei).
 *  - Daca o echipa are mai multi jucatori, muta intai boti si abia apoi oameni.
 *  - Daca oamenii s-au strans toti intr-o echipa, schimba un om cu un bot.
 *  - Dintre cei care pot fi mutati il alege pe cel care apropie cel mai mult
 *    puterea echipelor (fraguri / decese).
 *  - Un om mutat nu mai e mutat cateva runde, cat timp exista alta varianta.
 *  - Nu face nimic in timpul Turneului 2v2 (ipnet_events).
 *
 * Cvar-uri:
 *  ipnet_balance 1            1 = pornit, 0 = oprit
 *  ipnet_balance_diff 1       diferenta maxima permisa intre echipe
 *  ipnet_balance_immunity cd  cine are ORICARE din aceste accese nu e mutat
 *                             (c = kick, d = ban; VIP-ul "bt" NU e imun)
 *  ipnet_balance_cooldown 5   cate runde nu mai e mutat acelasi om
 *  ipnet_balance_msg 1        mesaj in chat cand e mutat un om (botii: fara mesaj)
 *
 * Comanda admin: amx_balance  (arata echipele si cine e imun)
 *
 * Necesita ReAPI + ReGameDLL.
 */
#include <amxmodx>
#include <amxmisc>
#include <reapi>

#define MAX_MOVES 16

enum { ANY_BOT = 0, ANY_HUMAN, ANY_HUMAN_FORCED }

new g_pOn, g_pDiff, g_pImmunity, g_pCooldown, g_pMsg, g_pAutoBalance
new g_oldAutoBalance = -1
new g_tourneyFile[160]
new g_round
new g_lastMove[MAX_PLAYERS + 1]

// starea echipelor, index 0 = T, 1 = CT
new g_total[2], g_humans[2], Float:g_power[2]

public plugin_init()
{
	register_plugin("IP-NET Balance", "1.0", "IP-NET")
	g_pOn = register_cvar("ipnet_balance", "1")
	g_pDiff = register_cvar("ipnet_balance_diff", "1")
	g_pImmunity = register_cvar("ipnet_balance_immunity", "cd")
	g_pCooldown = register_cvar("ipnet_balance_cooldown", "5")
	g_pMsg = register_cvar("ipnet_balance_msg", "1")
	g_pAutoBalance = get_cvar_pointer("mp_autoteambalance")

	register_concmd("amx_balance", "cmd_status", ADMIN_KICK, "- arata echipele si cine e imun la balans")

	// ipnet_events tine acest fisier cat timp se joaca turneul
	new dir[128]
	get_localinfo("amxx_datadir", dir, charsmax(dir))
	formatex(g_tourneyFile, charsmax(g_tourneyFile), "%s/ipnet_events_restore.cfg", dir)

	RegisterHookChain(RG_CSGameRules_RestartRound, "on_restart_round", false)
}

public plugin_end()
{
	restore_autobalance()
}

public client_putinserver(id)
{
	g_lastMove[id] = 0
}

public on_restart_round()
{
	g_round++
	if (file_exists(g_tourneyFile)) return
	if (!get_pcvar_num(g_pOn))
	{
		restore_autobalance()
		return
	}

	// balansul din joc nu stie de admini, deci il oprim cat timp lucreaza pluginul
	if (g_pAutoBalance && get_pcvar_num(g_pAutoBalance))
	{
		g_oldAutoBalance = get_pcvar_num(g_pAutoBalance)
		set_pcvar_num(g_pAutoBalance, 0)
	}

	balance_teams()
}

restore_autobalance()
{
	if (g_oldAutoBalance == -1) return
	set_pcvar_num(g_pAutoBalance, g_oldAutoBalance)
	g_oldAutoBalance = -1
}

balance_teams()
{
	new maxDiff = max(get_pcvar_num(g_pDiff), 1)
	new moves

	count_teams()

	// 1. echipe egale ca numar
	while (moves < MAX_MOVES && abs(g_total[0] - g_total[1]) > maxDiff)
	{
		new from = g_total[0] > g_total[1] ? 0 : 1
		new bool:humanFirst = g_humans[from] - g_humans[1 - from] >= 2

		new id = pick_player(from, humanFirst ? ANY_HUMAN : ANY_BOT)
		if (!id) id = pick_player(from, humanFirst ? ANY_BOT : ANY_HUMAN)
		if (!id) id = pick_player(from, ANY_HUMAN_FORCED)
		if (!id) break // au ramas doar admini

		move_player(id, from)
		moves++
	}

	// 2. oamenii impartiti egal: un om trece dincolo, un bot vine in locul lui
	while (moves < MAX_MOVES && abs(g_humans[0] - g_humans[1]) >= 2)
	{
		new from = g_humans[0] > g_humans[1] ? 0 : 1
		new human = pick_player(from, ANY_HUMAN)
		new bot = pick_player(1 - from, ANY_BOT)
		if (!human || !bot) break

		move_player(human, from)
		move_player(bot, 1 - from)
		moves += 2
	}
}

team_index(id)
{
	switch (get_member(id, m_iTeam))
	{
		case TEAM_TERRORIST: return 0
		case TEAM_CT: return 1
	}
	return -1
}

Float:player_power(id)
{
	return float(max(get_user_frags(id), 0) + 5) / float(max(get_user_deaths(id), 0) + 5)
}

count_teams()
{
	for (new t = 0; t < 2; t++)
	{
		g_total[t] = 0
		g_humans[t] = 0
		g_power[t] = 0.0
	}
	for (new id = 1; id <= MaxClients; id++)
	{
		if (!is_user_connected(id)) continue
		new t = team_index(id)
		if (t == -1) continue
		g_total[t]++
		if (!is_user_bot(id)) g_humans[t]++
		g_power[t] += player_power(id)
	}
}

bool:is_immune(id)
{
	if (is_user_bot(id)) return false
	new flags[32]
	get_pcvar_string(g_pImmunity, flags, charsmax(flags))
	return (get_user_flags(id) & read_flags(flags)) != 0
}

// cel mai potrivit jucator de mutat din echipa "from", 0 daca nu e nimeni
pick_player(from, type)
{
	new best, Float:bestGap
	new cooldown = get_pcvar_num(g_pCooldown)

	for (new id = 1; id <= MaxClients; id++)
	{
		if (!is_user_connected(id) || team_index(id) != from) continue
		if (bool:is_user_bot(id) != (type == ANY_BOT)) continue
		if (get_member(id, m_iJoiningState) != JOINED) continue // inca alege echipa / modelul
		if (is_immune(id)) continue
		if (type == ANY_HUMAN && g_lastMove[id] && g_round - g_lastMove[id] <= cooldown) continue

		new Float:gap = floatabs(g_power[from] - g_power[1 - from] - 2.0 * player_power(id))
		if (!best || gap < bestGap)
		{
			best = id
			bestGap = gap
		}
	}
	return best
}

move_player(id, from)
{
	new to = 1 - from
	new Float:power = player_power(id)

	rg_switch_team(id)

	g_total[from]--
	g_total[to]++
	g_power[from] -= power
	g_power[to] += power
	if (is_user_bot(id)) return

	g_humans[from]--
	g_humans[to]++
	g_lastMove[id] = g_round

	log_amx("[IP-NET Balance] %n mutat la %s", id, to ? "CT" : "T")
	if (!get_pcvar_num(g_pMsg)) return
	client_print_color(0, print_team_default, "^4[IP-NET]^1 Echipe echilibrate: ^3%n^1 a trecut la ^4%s^1.", id, to ? "CT" : "T")
	set_hudmessage(255, 60, 60, -1.0, 0.3, 0, 0.0, 5.0, 0.1, 0.3, -1)
	show_hudmessage(id, "Ai fost mutat la %s^npentru echipe egale", to ? "CT" : "T")
}

public cmd_status(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED
	count_teams()
	console_print(id, "[IP-NET Balance] %s", get_pcvar_num(g_pOn) ? "pornit" : "oprit")
	console_print(id, "T: %d (%d oameni) | CT: %d (%d oameni)", g_total[0], g_humans[0], g_total[1], g_humans[1])
	for (new i = 1; i <= MaxClients; i++)
	{
		if (is_user_connected(i) && is_immune(i)) console_print(id, "imun: %n", i)
	}
	return PLUGIN_HANDLED
}
