/*
 * IP-NET Skins — skinuri de arme și modele de jucători din panoul web (AMX Mod X 1.8.2+)
 *
 * Merge împreună cu ipnet_webpanel (folosește același folder de date):
 *   addons/amxmodx/data/webpanel/precache.txt  modelele de încărcat la schimbarea hărții (scris de panou)
 *                                              "v models/ipnet/v_ak47_x.mdl" | "p models/ipnet/p_ak47_x.mdl" | "m nume_model"
 *   addons/amxmodx/data/webpanel/skins.tsv     ce are echipat fiecare jucător (scris de panou)
 *                                              "S <tab> SteamID <tab> id_armă <tab> v_model <tab> p_model"  (ambele echipe)
 *                                              "ST ..." doar Tero, "SCT ..." doar CT (loadout separat T/CT)
 *                                              "M <tab> SteamID <tab> T|CT <tab> nume_model"
 *                                              "C <tab> SteamID <tab> credite"
 *   addons/amxmodx/data/webpanel/codes.tsv     codurile de logare pe site (scris de plugin)
 *
 * Comenzi jucători:  /cont (sau /skins) — primește un cod pentru inventarul de pe site
 *                    /credite           — câte credite ai
 * Comandă server:    wp_skins_reload     — recitește skins.tsv (o trimite panoul după fiecare schimbare)
 *
 * 1.3: boții își pun și ei skinuri (din cele deja încărcate pe hartă), DOAR când sunt morți,
 *      cu pauză per bot și între boți. Cvar-uri: ipnet_skins_bots 1, ipnet_skins_bots_chance 35,
 *      ipnet_skins_bots_gap 240, ipnet_skins_bots_global_gap 8, ipnet_skins_bots_announce 1
 *
 * Modelele noi se încarcă doar la schimbarea hărții (limitare CS 1.6: precache).
 * Module: cstrike, fakemeta, hamsandwich (standard în AMX Mod X).
 */

#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "IP-NET Skins"
#define VERSION "1.3"
#define AUTHOR  "IP-NET"

#define MAX_PRECACHE 120
#define OFF_PLAYER 41      // m_pPlayer (armă)
#define OFF_ACTIVE 373     // m_pActiveItem (jucător)

new g_dir[128];
new Trie:g_ok;      // modele încărcate (precache) -> 1
new Trie:g_v;       // "SteamID|id_armă|T" / "SteamID|id_armă|CT" -> v_model
new Trie:g_p;       // la fel -> p_model
new Trie:g_m;       // "SteamID|T" / "SteamID|CT" -> nume model jucător
new Trie:g_cred;    // SteamID -> credite
new g_auth[33][35];
new bool:g_hasModel[33];
new g_lastCode[33];
new g_pUrl;

// skinuri pentru boti (din modelele v_ incarcate in plugin_precache)
#define MAX_BOTSKINS 120
new g_bsV[MAX_BOTSKINS][96];
new g_bsP[MAX_BOTSKINS][96];
new g_bsWeapon[MAX_BOTSKINS];
new g_bsName[MAX_BOTSKINS][48];
new g_bsCount;
new Trie:g_bv;      // "BOTn|id_arma" -> v_model
new Trie:g_bp;      // "BOTn|id_arma" -> p_model
new g_botLast[33], g_botLastGlobal;
new g_pBots, g_pBotChance, g_pBotGap, g_pBotGlobal, g_pBotAnnounce;

new const WEAPONS[][] = {
	"weapon_p228", "weapon_scout", "weapon_hegrenade", "weapon_xm1014", "weapon_c4", "weapon_mac10", "weapon_aug",
	"weapon_smokegrenade", "weapon_elite", "weapon_fiveseven", "weapon_ump45", "weapon_sg550", "weapon_galil", "weapon_famas",
	"weapon_usp", "weapon_glock18", "weapon_awp", "weapon_mp5navy", "weapon_m249", "weapon_m3", "weapon_m4a1", "weapon_tmp",
	"weapon_g3sg1", "weapon_flashbang", "weapon_deagle", "weapon_sg552", "weapon_ak47", "weapon_knife", "weapon_p90"
};
new const CODE_CHARS[] = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

public plugin_precache()
{
	get_datadir(g_dir, charsmax(g_dir));
	add(g_dir, charsmax(g_dir), "/webpanel");
	if (!dir_exists(g_dir)) mkdir(g_dir);

	g_ok = TrieCreate();
	new path[160], line[200], kind[4], val[160], full[200], n = 0;
	formatex(path, charsmax(path), "%s/precache.txt", g_dir);
	new f = fopen(path, "rt");
	if (!f) return;
	while (!feof(f) && n < MAX_PRECACHE)
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (!line[0] || line[0] == ';') continue;
		strtok(line, kind, charsmax(kind), val, charsmax(val), ' ');
		trim(val);
		if (!val[0] || contain(val, "..") != -1) continue;
		if (kind[0] == 'm')
		{
			formatex(full, charsmax(full), "models/player/%s/%s.mdl", val, val);
			if (!file_exists(full)) { log_amx("[skins] lipsește %s", full); continue; }
			precache_model(full);
			TrieSetCell(g_ok, val, 1);
		}
		else
		{
			if (!file_exists(val)) { log_amx("[skins] lipsește %s", val); continue; }
			precache_model(val);
			TrieSetCell(g_ok, val, 1);
			if (kind[0] == 'v' && g_bsCount < MAX_BOTSKINS && strlen(val) < 95)
				copy(g_bsV[g_bsCount++], 95, val);
		}
		n++;
	}
	fclose(f);
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	g_pUrl = register_cvar("wp_skins_url", "ip-net.ro/admin/?p=inv");
	g_v = TrieCreate(); g_p = TrieCreate(); g_m = TrieCreate(); g_cred = TrieCreate();
	g_bv = TrieCreate(); g_bp = TrieCreate();
	g_pBots = register_cvar("ipnet_skins_bots", "1");
	g_pBotChance = register_cvar("ipnet_skins_bots_chance", "35");
	g_pBotGap = register_cvar("ipnet_skins_bots_gap", "240");
	g_pBotGlobal = register_cvar("ipnet_skins_bots_global_gap", "8");
	g_pBotAnnounce = register_cvar("ipnet_skins_bots_announce", "1");
	RegisterHam(Ham_Killed, "player", "fw_killed", 1);
	prepare_bot_skins();

	for (new i = 0; i < sizeof WEAPONS; i++) RegisterHam(Ham_Item_Deploy, WEAPONS[i], "fw_deploy", 1);
	RegisterHam(Ham_Spawn, "player", "fw_spawn", 1);

	register_srvcmd("wp_skins_reload", "cmd_reload");
	register_clcmd("say /cont", "cmd_code");
	register_clcmd("say /skins", "cmd_code");
	register_clcmd("say_team /cont", "cmd_code");
	register_clcmd("say /credite", "cmd_credits");
	register_clcmd("say_team /credite", "cmd_credits");
	// unele pluginuri transformă „/cont” din chat în comanda de consolă „amx_cont”
	register_clcmd("amx_cont", "cmd_code");
	register_clcmd("amx_skins", "cmd_code");
	register_clcmd("amx_credite", "cmd_credits");
	register_clcmd("cont", "cmd_code");

	trim_codes();
	load_skins();
}

public plugin_end()
{
	TrieDestroy(g_ok); TrieDestroy(g_v); TrieDestroy(g_p); TrieDestroy(g_m); TrieDestroy(g_cred);
	TrieDestroy(g_bv); TrieDestroy(g_bp);
}

public client_authorized(id)
{
	if (is_user_bot(id)) formatex(g_auth[id], charsmax(g_auth[]), "BOT%d", id);
	else get_user_authid(id, g_auth[id], charsmax(g_auth[]));
}
public client_putinserver(id)
{
	if (is_user_bot(id))
	{
		formatex(g_auth[id], charsmax(g_auth[]), "BOT%d", id);
		clear_bot_skins(id);
		g_botLast[id] = 0;
	}
	else get_user_authid(id, g_auth[id], charsmax(g_auth[]));
}
public client_disconnect(id)
{
	g_auth[id][0] = 0;
	g_hasModel[id] = false;
	g_lastCode[id] = 0;
}

// ---------------------------------------------------------------- citire skins.tsv
load_skins()
{
	TrieClear(g_v); TrieClear(g_p); TrieClear(g_m); TrieClear(g_cred);
	new path[160], line[400], t[4], auth[35], a[160], b[160], rest[400], key[48];
	formatex(path, charsmax(path), "%s/skins.tsv", g_dir);
	new f = fopen(path, "rt");
	if (!f) return;
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (!line[0]) continue;
		strtok(line, t, charsmax(t), rest, charsmax(rest), '^t');
		copy(line, charsmax(line), rest);
		strtok(line, auth, charsmax(auth), rest, charsmax(rest), '^t');
		copy(line, charsmax(line), rest);
		strtok(line, a, charsmax(a), rest, charsmax(rest), '^t');
		copy(b, charsmax(b), rest);
		trim(b);
		if (!auth[0] || !a[0]) continue;

		if (t[0] == 'S')
		{
			// a = id armă, b = "v_model<tab>p_model"
			new v[160], p[160];
			strtok(b, v, charsmax(v), p, charsmax(p), '^t');
			trim(p);
			// S = ambele echipe, ST = Tero, SCT = CT
			for (new tm = 0; tm < 2; tm++)
			{
				if (t[1] == 'T' && tm == 1) continue;
				if (t[1] == 'C' && tm == 0) continue;
				formatex(key, charsmax(key), "%s|%s|%s", auth, a, tm == 0 ? "T" : "CT");
				if (v[0] && TrieKeyExists(g_ok, v)) TrieSetString(g_v, key, v);
				if (p[0] && TrieKeyExists(g_ok, p)) TrieSetString(g_p, key, p);
			}
		}
		else if (t[0] == 'M')
		{
			formatex(key, charsmax(key), "%s|%s", auth, a);
			if (b[0] && TrieKeyExists(g_ok, b)) TrieSetString(g_m, key, b);
		}
		else if (t[0] == 'C')
		{
			TrieSetCell(g_cred, auth, str_to_num(a));
		}
	}
	fclose(f);
}

public cmd_reload()
{
	load_skins();
	new players[32], num, id, ent;
	get_players(players, num, "ach");
	for (new i = 0; i < num; i++)
	{
		id = players[i];
		ent = get_pdata_cbase(id, OFF_ACTIVE, 5);
		if (ent > 0) apply_weapon(id, ent);
		apply_model(id);
	}
	server_print("[IP-NET Skins] skins.tsv recitit.");
	return PLUGIN_HANDLED;
}

// ---------------------------------------------------------------- aplicare
public fw_deploy(ent)
{
	if (!pev_valid(ent)) return HAM_IGNORED;
	new id = get_pdata_cbase(ent, OFF_PLAYER, 4);
	if (id < 1 || id > 32 || !is_user_alive(id)) return HAM_IGNORED;
	apply_weapon(id, ent);
	return HAM_IGNORED;
}

apply_weapon(id, ent)
{
	if (!g_auth[id][0]) return;
	new key[48], model[160];
	new CsTeams:team = cs_get_user_team(id);
	if (team != CS_TEAM_T && team != CS_TEAM_CT) return;
	if (is_user_bot(id))
	{
		formatex(key, charsmax(key), "BOT%d|%d", id, cs_get_weapon_id(ent));
		if (TrieGetString(g_bv, key, model, charsmax(model))) set_pev(id, pev_viewmodel2, model);
		if (TrieGetString(g_bp, key, model, charsmax(model))) set_pev(id, pev_weaponmodel2, model);
		return;
	}
	formatex(key, charsmax(key), "%s|%d|%s", g_auth[id], cs_get_weapon_id(ent), team == CS_TEAM_T ? "T" : "CT");
	if (TrieGetString(g_v, key, model, charsmax(model))) set_pev(id, pev_viewmodel2, model);
	if (TrieGetString(g_p, key, model, charsmax(model))) set_pev(id, pev_weaponmodel2, model);
}

public fw_spawn(id)
{
	if (is_user_alive(id)) apply_model(id);
}

apply_model(id)
{
	if (!g_auth[id][0]) return;
	new CsTeams:team = cs_get_user_team(id);
	if (team != CS_TEAM_T && team != CS_TEAM_CT) return;
	new key[48], model[64];
	formatex(key, charsmax(key), "%s|%s", g_auth[id], team == CS_TEAM_T ? "T" : "CT");
	if (TrieGetString(g_m, key, model, charsmax(model)))
	{
		cs_set_user_model(id, model);
		g_hasModel[id] = true;
	}
	else if (g_hasModel[id])
	{
		cs_reset_user_model(id);
		g_hasModel[id] = false;
	}
}

// ---------------------------------------------------------------- cod de logare pe site
public cmd_code(id)
{
	new auth[35];
	get_user_authid(id, auth, charsmax(auth));
	if (!(contain(auth, "STEAM_") == 0 || contain(auth, "VALVE_") == 0) || contain(auth, "LAN") != -1 || contain(auth, "PENDING") != -1)
	{
		client_print(id, print_chat, "[IP-NET] Contul tău nu are SteamID valid, nu poți folosi inventarul.");
		return PLUGIN_HANDLED;
	}
	new now = get_systime();
	if (now - g_lastCode[id] < 15)
	{
		client_print(id, print_chat, "[IP-NET] Așteaptă câteva secunde.");
		return PLUGIN_HANDLED;
	}
	g_lastCode[id] = now;

	new code[8];
	for (new i = 0; i < 6; i++) code[i] = CODE_CHARS[random_num(0, charsmax(CODE_CHARS) - 1)];
	code[6] = 0;

	new name[32], line[160], path[160], url[96];
	get_user_name(id, name, charsmax(name));
	for (new i = 0; name[i]; i++) if (name[i] == '^t' || name[i] == '^n' || name[i] == '^r') name[i] = ' ';
	formatex(line, charsmax(line), "%d^t%s^t%s^t%s^n", now, auth, name, code);
	formatex(path, charsmax(path), "%s/codes.tsv", g_dir);
	new f = fopen(path, "at");
	if (f) { fputs(f, line); fclose(f); }

	get_pcvar_string(g_pUrl, url, charsmax(url));
	client_print(id, print_chat, "[IP-NET] Codul tău: %s (valabil 15 minute)", code);
	client_print(id, print_chat, "[IP-NET] Intră pe %s și scrie codul.", url);
	return PLUGIN_HANDLED;
}

public cmd_credits(id)
{
	new c;
	if (g_auth[id][0] && TrieGetCell(g_cred, g_auth[id], c))
		client_print(id, print_chat, "[IP-NET] Ai %d credite. Deschizi cutii pe site (/cont).", c);
	else
		client_print(id, print_chat, "[IP-NET] Primești credite cât joci. Scrie /cont ca să intri în inventar.");
	return PLUGIN_HANDLED;
}

// codes.tsv nu are voie să crească la nesfârșit
trim_codes()
{
	new path[160];
	formatex(path, charsmax(path), "%s/codes.tsv", g_dir);
	if (file_exists(path) && file_size(path) > 65536) delete_file(path);
}

// ---------------------------------------------------------------- boti
prepare_bot_skins()
{
	// din "models/.../v_ak47_asiimov.mdl" scoatem arma (ak47) si numele (asiimov)
	new keep = 0, file[96], wname[32], wfull[40], rest[64], p[96];
	for (new i = 0; i < g_bsCount; i++)
	{
		new slash = -1;
		for (new c = 0; g_bsV[i][c]; c++) if (g_bsV[i][c] == '/') slash = c;
		copy(file, charsmax(file), g_bsV[i][slash + 1]);
		if (file[0] != 'v' || file[1] != '_') continue;
		replace(file, charsmax(file), ".mdl", "");
		strtok(file[2], wname, charsmax(wname), rest, charsmax(rest), '_');
		if (equal(wname, "mp5")) copy(wname, charsmax(wname), "mp5navy");
		formatex(wfull, charsmax(wfull), "weapon_%s", wname);
		new wid = get_weaponid(wfull);
		if (wid <= 0) continue;
		copy(p, charsmax(p), g_bsV[i]);
		replace(p, charsmax(p), "/v_", "/p_");
		if (keep != i) copy(g_bsV[keep], 95, g_bsV[i]);
		g_bsWeapon[keep] = wid;
		g_bsP[keep][0] = 0;
		if (TrieKeyExists(g_ok, p)) copy(g_bsP[keep], 95, p);
		strtoupper(wname);
		for (new c = 0; rest[c]; c++) if (rest[c] == '_') rest[c] = ' ';
		if (rest[0]) formatex(g_bsName[keep], 47, "%s | %s", wname, rest);
		else copy(g_bsName[keep], 47, wname);
		keep++;
	}
	g_bsCount = keep;
}

clear_bot_skins(id)
{
	new key[32];
	for (new w = 1; w <= 30; w++)
	{
		formatex(key, charsmax(key), "BOT%d|%d", id, w);
		TrieDeleteKey(g_bv, key);
		TrieDeleteKey(g_bp, key);
	}
}

public fw_killed(victim, attacker, shouldgib)
{
	if (victim < 1 || victim > 32 || !is_user_bot(victim) || !get_pcvar_num(g_pBots) || !g_bsCount) return HAM_IGNORED;
	// botul e mort acum: alege un skin dupa o mica pauza, ca un jucator care se uita prin inventar
	set_task(random_float(2.0, 6.0), "bot_pick_skin", victim);
	return HAM_IGNORED;
}

public bot_pick_skin(id)
{
	if (!is_user_connected(id) || !is_user_bot(id) || is_user_alive(id)) return;
	if (random_num(1, 100) > get_pcvar_num(g_pBotChance)) return;
	new now = get_systime();
	if (g_botLast[id] && now - g_botLast[id] < get_pcvar_num(g_pBotGap)) return;
	if (now - g_botLastGlobal < get_pcvar_num(g_pBotGlobal)) return;
	g_botLast[id] = now;
	g_botLastGlobal = now;

	new i = random_num(0, g_bsCount - 1);
	new key[32];
	formatex(key, charsmax(key), "BOT%d|%d", id, g_bsWeapon[i]);
	TrieSetString(g_bv, key, g_bsV[i]);
	if (g_bsP[i][0]) TrieSetString(g_bp, key, g_bsP[i]);
	else TrieDeleteKey(g_bp, key);

	if (get_pcvar_num(g_pBotAnnounce))
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		client_print(0, print_chat, "[IP-NET] %s si-a echipat skin-ul %s. Vrei si tu? Scrie /skins", name, g_bsName[i]);
	}
}
