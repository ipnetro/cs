/* IP-NET Live 1.0
 * Sends this server's live status (map, players, top players, last kills, team score)
 * every few seconds to the IP-NET live service (Cloudflare Worker), used by the Kick
 * stream overlay and the BotRix !players / !top commands.
 * While the Kick stream is live, shows "We're LIVE on kick.com/ipnetro" in game.
 * 1.1: Kick loyalty rewards (BotRix !credits / !vip): the service returns pending rewards,
 *      the plugin gives them to the matching online player through the web panel
 *      (data/webpanel/events.tsv, same as event prizes) and reports them as claimed.
 *
 * Settings: addons/amxmodx/configs/ipnet_live.cfg (key + host), cvars:
 *   ipnet_live 1            on/off
 *   ipnet_live_host         worker host (plain HTTP, port 80)
 *   ipnet_live_key          push key
 *   ipnet_live_srv          classic|xmax|classy (empty = by hostport 27015/27016/27017)
 *   ipnet_live_freq 10      seconds between updates
 *   ipnet_live_msg 1        in-game LIVE message while streaming
 *   ipnet_live_msg_freq 240 seconds between LIVE messages
 *   ipnet_live_debug 0      log responses
 */
#include <amxmodx>
#include <amxmisc>
#include <sockets>

#define PLUGIN  "IP-NET Live"
#define VERSION "1.1"

#define TASK_PUSH 7301
#define TASK_POLL 7302
#define TASK_MSG  7303
#define MAX_KILLS 5

new g_cvOn, g_cvHost, g_cvKey, g_cvSrv, g_cvFreq, g_cvMsg, g_cvMsgFreq, g_cvDebug;
new g_sock, g_state, g_ticks;
new g_body[3072], g_req[3600];
new g_kills[MAX_KILLS][160], g_killCount;
new g_scoreT, g_scoreCT;
new bool:g_live;
new g_srvName[16];
new g_resp[2600], g_respLen;
new g_claimed[512];      // JSON list items of claimed reward ids, sent with the next update
new g_sentClaimed[512];

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, "IP-NET");
	g_cvOn      = register_cvar("ipnet_live", "1");
	g_cvHost    = register_cvar("ipnet_live_host", "ipnet-live.staicu-liviu.workers.dev");
	g_cvKey     = register_cvar("ipnet_live_key", "", FCVAR_PROTECTED);
	g_cvSrv     = register_cvar("ipnet_live_srv", "");
	g_cvFreq    = register_cvar("ipnet_live_freq", "10");
	g_cvMsg     = register_cvar("ipnet_live_msg", "1");
	g_cvMsgFreq = register_cvar("ipnet_live_msg_freq", "240");
	g_cvDebug   = register_cvar("ipnet_live_debug", "0");

	register_event("DeathMsg", "ev_death", "a");
	register_event("TeamScore", "ev_teamscore", "a");
	register_srvcmd("ipnet_live_status", "cmd_status");
}

public plugin_cfg()
{
	new cfg[128];
	get_configsdir(cfg, charsmax(cfg));
	add(cfg, charsmax(cfg), "/ipnet_live.cfg");
	if (file_exists(cfg)) server_cmd("exec %s", cfg);
	set_task(5.0, "start_tasks");
}

public start_tasks()
{
	get_pcvar_string(g_cvSrv, g_srvName, charsmax(g_srvName));
	if (!g_srvName[0])
	{
		switch (get_cvar_num("hostport"))
		{
			case 27016: copy(g_srvName, charsmax(g_srvName), "xmax");
			case 27017: copy(g_srvName, charsmax(g_srvName), "classy");
			default:    copy(g_srvName, charsmax(g_srvName), "classic");
		}
	}
	new Float:f = get_pcvar_float(g_cvFreq);
	if (f < 5.0) f = 5.0;
	set_task(f, "push_status", TASK_PUSH, _, _, "b");
	new Float:m = get_pcvar_float(g_cvMsgFreq);
	if (m < 60.0) m = 60.0;
	set_task(m, "live_message", TASK_MSG, _, _, "b");
	push_status();
}

public plugin_end()
{
	close_sock();
}

public cmd_status()
{
	server_print("[IP-NET Live] %s srv=%s host state=%d live=%d", VERSION, g_srvName, g_state, g_live);
	return PLUGIN_HANDLED;
}

public ev_teamscore()
{
	new team[16];
	read_data(1, team, charsmax(team));
	if (team[0] == 'T') g_scoreT = read_data(2);
	else if (team[0] == 'C') g_scoreCT = read_data(2);
}

public ev_death()
{
	new killer = read_data(1), victim = read_data(2), hs = read_data(3);
	new weapon[32], kn[64], vn[64], ke[96], ve[96];
	read_data(4, weapon, charsmax(weapon));
	if (!is_user_connected(victim)) return;
	get_user_name(victim, vn, charsmax(vn));
	if (killer && is_user_connected(killer) && killer != victim) get_user_name(killer, kn, charsmax(kn));
	else copy(kn, charsmax(kn), "");
	json_escape(kn, ke, charsmax(ke));
	json_escape(vn, ve, charsmax(ve));

	// shift older kills down, newest first
	for (new i = MAX_KILLS - 1; i > 0; i--) copy(g_kills[i], charsmax(g_kills[]), g_kills[i - 1]);
	formatex(g_kills[0], charsmax(g_kills[]), "{^"k^":^"%s^",^"v^":^"%s^",^"w^":^"%s^",^"hs^":%d}", ke, ve, weapon, hs ? 1 : 0);
	if (g_killCount < MAX_KILLS) g_killCount++;
}

json_escape(const src[], dst[], len)
{
	new j = 0, c;
	for (new i = 0; src[i] && j < len - 2; i++)
	{
		c = src[i];
		if (c == '"' || c == '\') { dst[j++] = '\'; dst[j++] = c; }
		else if (c < 32) { dst[j++] = ' '; }
		else dst[j++] = c;
	}
	dst[j] = 0;
}

build_body()
{
	new map[32], players[32], num, humans, bots, id;
	get_mapname(map, charsmax(map));
	get_players(players, num);

	// top 5 by frags (ties: fewer deaths)
	new order[32], cnt = 0;
	for (new i = 0; i < num; i++)
	{
		id = players[i];
		if (is_user_hltv(id)) continue;
		if (is_user_bot(id)) bots++; else humans++;
		new t = get_user_team(id);
		if (t != 1 && t != 2) continue;
		order[cnt++] = id;
	}
	for (new a = 0; a < cnt; a++)
		for (new b = a + 1; b < cnt; b++)
		{
			new fa = get_user_frags(order[a]), fb = get_user_frags(order[b]);
			if (fb > fa || (fb == fa && get_user_deaths(order[b]) < get_user_deaths(order[a])))
			{
				new tmp = order[a]; order[a] = order[b]; order[b] = tmp;
			}
		}

	new len = formatex(g_body, charsmax(g_body), "{^"map^":^"%s^",^"players^":%d,^"humans^":%d,^"bots^":%d,^"max^":%d,^"timeleft^":%d,^"t^":%d,^"ct^":%d,^"top^":[",
		map, humans + bots, humans, bots, get_maxplayers(), get_timeleft(), g_scoreT, g_scoreCT);

	new name[64], esc[96];
	for (new i = 0; i < cnt && i < 5; i++)
	{
		id = order[i];
		get_user_name(id, name, charsmax(name));
		json_escape(name, esc, charsmax(esc));
		len += formatex(g_body[len], charsmax(g_body) - len, "%s{^"n^":^"%s^",^"k^":%d,^"d^":%d,^"tm^":%d}", i ? "," : "", esc, get_user_frags(id), get_user_deaths(id), get_user_team(id));
	}
	len += formatex(g_body[len], charsmax(g_body) - len, "],^"kills^":[");
	for (new i = 0; i < g_killCount; i++)
		len += formatex(g_body[len], charsmax(g_body) - len, "%s%s", i ? "," : "", g_kills[i]);
	len += formatex(g_body[len], charsmax(g_body) - len, "],^"claimed^":[%s]}", g_claimed);
	copy(g_sentClaimed, charsmax(g_sentClaimed), g_claimed);
	return len;
}

close_sock()
{
	if (g_sock > 0) socket_close(g_sock);
	g_sock = 0;
	g_state = 0;
	remove_task(TASK_POLL);
}

public push_status()
{
	if (!get_pcvar_num(g_cvOn)) return;
	new key[64], host[96];
	get_pcvar_string(g_cvKey, key, charsmax(key));
	get_pcvar_string(g_cvHost, host, charsmax(host));
	if (!key[0] || !host[0]) return;

	close_sock();
	new blen = build_body();
	formatex(g_req, charsmax(g_req), "POST /push?srv=%s&k=%s HTTP/1.1^r^nHost: %s^r^nUser-Agent: ipnet-live/%s^r^nContent-Type: application/json^r^nContent-Length: %d^r^nConnection: close^r^n^r^n%s",
		g_srvName, key, host, VERSION, blen, g_body);

	new err;
	g_sock = socket_open(host, 80, SOCKET_TCP, err, SOCK_NON_BLOCKING|SOCK_LIBC_ERRORS);
	// non-blocking connect reports EINPROGRESS (115) while the connection is being made
	if (g_sock <= 0 || (err && err != 115))
	{
		if (get_pcvar_num(g_cvDebug)) log_amx("[IP-NET Live] open failed err=%d", err);
		g_sock = 0;
		return;
	}
	g_state = 1;
	g_ticks = 0;
	g_respLen = 0;
	g_resp[0] = 0;
	set_task(0.1, "poll_sock", TASK_POLL, _, _, "b");
}

public poll_sock()
{
	if (g_sock <= 0) { close_sock(); return; }
	if (++g_ticks > 60) // 6 s timeout
	{
		if (get_pcvar_num(g_cvDebug)) log_amx("[IP-NET Live] timeout state=%d", g_state);
		close_sock();
		return;
	}
	if (g_state == 1)
	{
		if (socket_is_writable(g_sock, 0))
		{
			socket_send(g_sock, g_req, strlen(g_req));
			g_state = 2;
		}
		return;
	}
	if (g_state == 2 && socket_is_readable(g_sock, 0))
	{
		new n = socket_recv(g_sock, g_resp[g_respLen], charsmax(g_resp) - g_respLen);
		if (n > 0)
		{
			g_respLen += n;
			if (g_respLen > charsmax(g_resp)) g_respLen = charsmax(g_resp);
			g_resp[g_respLen] = 0;
			if (contain(g_resp, "^nEND") == -1 && g_respLen < charsmax(g_resp)) return; // wait for the rest
		}
		handle_response();
		close_sock();
	}
}

handle_response()
{
	if (contain(g_resp, "LIVE=1") != -1) g_live = true;
	else if (contain(g_resp, "LIVE=0") != -1) g_live = false;
	else return;

	// the update reached the service: rewards reported in it are done
	if (g_sentClaimed[0]) remove_claimed();

	if (get_pcvar_num(g_cvDebug))
	{
		new line[96];
		copyc(line, charsmax(line), g_resp, '^r');
		log_amx("[IP-NET Live] %s live=%d", line, g_live);
	}

	// reward lines: R|id|type|value|name
	new pos = 0, i = contain(g_resp, "^nR|");
	while (i != -1)
	{
		pos += i + 1;
		new line[160];
		copyc(line, charsmax(line), g_resp[pos], '^n');
		give_reward(line);
		i = contain(g_resp[pos], "^nR|");
	}
}

remove_claimed()
{
	// drop the ids we just sent from g_claimed (new ones may have been added meanwhile)
	if (equal(g_claimed, g_sentClaimed)) g_claimed[0] = 0;
	else if (strlen(g_claimed) > strlen(g_sentClaimed) && equal(g_claimed, g_sentClaimed, strlen(g_sentClaimed)))
	{
		new rest[512];
		copy(rest, charsmax(rest), g_claimed[strlen(g_sentClaimed) + 1]);
		copy(g_claimed, charsmax(g_claimed), rest);
	}
	g_sentClaimed[0] = 0;
}

give_reward(const line[])
{
	new tag[4], id[24], type[12], val[8], name[64], rest[160];
	strtok(line, tag, charsmax(tag), rest, charsmax(rest), '|');
	strtok(rest, id, charsmax(id), rest, charsmax(rest), '|');
	strtok(rest, type, charsmax(type), rest, charsmax(rest), '|');
	strtok(rest, val, charsmax(val), name, charsmax(name), '|');
	trim(name);
	if (!id[0] || !name[0]) return;
	if (containi(g_claimed, id) != -1) return;

	new players[32], num, pname[64], auth[40];
	get_players(players, num, "ch"); // humans only, no HLTV
	for (new k = 0; k < num; k++)
	{
		get_user_name(players[k], pname, charsmax(pname));
		if (!equali(pname, name)) continue;
		get_user_authid(players[k], auth, charsmax(auth));
		if (containi(auth, "STEAM_") != 0 || containi(auth, "PENDING") != -1 || containi(auth, "LAN") != -1)
		{
			client_print_color(players[k], print_team_default, "^4[IP-NET]^1 You have a Kick reward waiting, but it needs a valid Steam ID.");
			return;
		}
		new file[160], esc[64];
		get_localinfo("amxx_datadir", file, charsmax(file));
		add(file, charsmax(file), "/webpanel");
		if (!dir_exists(file)) mkdir(file);
		add(file, charsmax(file), "/events.tsv");
		copy(esc, charsmax(esc), pname);
		replace_all(esc, charsmax(esc), "^t", " ");
		new out[256];
		formatex(out, charsmax(out), "kick-%d-%s^t%s^t%s^t%s^t%s^tKick loyalty reward", get_systime(), id, equali(type, "vip") ? "vip" : "credits", auth, esc, val);
		write_file(file, out);

		if (g_claimed[0]) add(g_claimed, charsmax(g_claimed), ",");
		new q[32];
		formatex(q, charsmax(q), "^"%s^"", id);
		add(g_claimed, charsmax(g_claimed), q);

		if (equali(type, "vip"))
			client_print_color(players[k], print_team_default, "^4[IP-NET]^1 Thanks for watching ^3kick.com/ipnetro^1! You got ^4VIP for %s days^1 (active within a few minutes).", val);
		else
			client_print_color(players[k], print_team_default, "^4[IP-NET]^1 Thanks for watching ^3kick.com/ipnetro^1! You got ^4%s credits^1 (added within a few minutes).", val);
		log_amx("[IP-NET Live] Kick reward %s %s %s -> %s (%s)", id, type, val, pname, auth);
		return;
	}
}

public live_message()
{
	if (!g_live || !get_pcvar_num(g_cvMsg)) return;
	client_print_color(0, print_team_default, "^4[IP-NET]^1 We're ^4LIVE^1 on ^3kick.com/ipnetro^1 - come watch the servers live!");
	set_hudmessage(255, 30, 46, 0.02, 0.18, 0, 0.0, 6.0, 0.3, 0.5, -1);
	show_hudmessage(0, "LIVE NOW: kick.com/ipnetro");
}
