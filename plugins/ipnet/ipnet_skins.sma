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
 * 1.4: boții primesc skin doar pentru armele pe care chiar le folosesc (ținute în mână în viața asta),
 *      iar pluginul încarcă singur un set mic de skinuri pentru boți din configs/ipnet_skins_bots.ini
 *      (câte un model pe rând; dacă fișierul lipsește se folosește lista din cod). Nume arme csgo
 *      (glock, mac, xm, p250, nova, cuțite karambit/flip/gut/...) sunt mapate pe armele CS 1.6.
 *
 * 1.5: skinurile se văd și pe HLTV. Clientul conectat la HLTV nu primește v_model de la server, ci îl
 *      calculează din p_model (".../p_x.mdl" -> ".../v_x.mdl"). De aceea fiecare skin are acum și un p_ cu
 *      același nume (copie după p_ standard, făcută automat de plugin dacă lipsește).
 *      Boții craftează câte un skin doar când sunt morți, în ritmul din 1.4 (chance/gap), și îl păstrează și pe harta următoare
 *      (data/webpanel/botskins.tsv).
 *      Cvar nou: ipnet_skins_bots_announce_gap 90. Comandă server: ipnet_skins_status
 *
 * 1.6: alte pluginuri (ex. gm_weapon_models pe classic) puneau modelele lor peste skin imediat după ce arma
 *      era scoasă. Acum skinul e pus la loc de fiecare dată când se schimbă modelul (CurWeapon + PostThink).
 *
 * 1.7: fișierele p_ pentru HLTV sunt OPRITE implicit. HLTV nu le dă spectatorilor care nu le au, iar jocul lor
 *      se deconectează ("Cannot continue without model"). Se pornesc doar dacă există configs/ipnet_skins_hltv.ini,
 *      după ce toți cei care se uită pe HLTV au fișierele. Fără ele, skinurile se văd doar în joc.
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
#define VERSION "1.7"
#define AUTHOR  "IP-NET"

#define MAX_PRECACHE 120
#define MAX_MODEL_INDEX 350   // peste atât nu mai încărcăm p_ (motorul are maxim 512 modele)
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
new Trie:g_bv;      // "nume_bot|id_arma" -> v_model
new Trie:g_bp;      // "nume_bot|id_arma" -> p_model
new g_botLast[33], g_botLastGlobal, g_botLastSay;
new g_pBotSayGap;
new g_lastIndex, g_maxIndex, g_pCount;
new g_seenV[33], g_seenW[33];
new g_botUsed[33];   // bitmask CSW_* tinute in mana in viata curenta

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

	register_forward(FM_PrecacheModel, "fw_precache_model", 1);
	g_ok = TrieCreate();
	new path[160], line[200], kind[4], val[160], full[200], n = 0;
	formatex(path, charsmax(path), "%s/precache.txt", g_dir);
	new f = fopen(path, "rt");
	if (!f) { precache_bot_pool(); return; }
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
			g_lastIndex = precache_model(val);
			TrieSetCell(g_ok, val, 1);
			if (kind[0] == 'v') precache_hltv_p(val);
			if (kind[0] == 'v' && g_bsCount < MAX_BOTSKINS && strlen(val) < 95)
				copy(g_bsV[g_bsCount++], 95, val);
		}
		n++;
	}
	fclose(f);
	precache_bot_pool();
}

new const BOT_POOL[][] = {
	"models/csgoclassyv21/v_ak47_asiimov.mdl", "models/csgoclassyv21/v_ak47_redline.mdl", "models/csgoclassyv21/v_ak47_vulcan.mdl",
	"models/csgoclassyv21/v_m4a1_hyper.mdl", "models/csgoclassyv21/v_m4a1_golden.mdl",
	"models/csgoclassyv21/v_awp_asiimov.mdl", "models/csgoclassyv21/v_awp_dragonlore.mdl",
	"models/csgoclassyv21/v_deagle_0.mdl", "models/csgoclassyv21/v_usp_0.mdl", "models/csgoclassyv21/v_glock_0.mdl",
	"models/csgoclassyv21/v_flip_fade.mdl", "models/csgoclassyv21/v_gut_lore.mdl"
};

add_bot_model(const val[])
{
	if (!val[0] || contain(val, "..") != -1 || g_bsCount >= MAX_BOTSKINS || strlen(val) >= 95) return;
	for (new i = 0; i < g_bsCount; i++) if (equal(g_bsV[i], val)) return;
	if (!file_exists(val)) { log_amx("[skins] boti: lipseste %s", val); return; }
	if (!TrieKeyExists(g_ok, val)) { g_lastIndex = precache_model(val); TrieSetCell(g_ok, val, 1); precache_hltv_p(val); }
	copy(g_bsV[g_bsCount++], 95, val);
}

public fw_precache_model(const model[])
{
	new idx = get_orig_retval();
	if (idx > g_maxIndex) g_maxIndex = idx;
	return FMRES_IGNORED;
}

// "models/x/v_ak47_y.mdl" -> "models/x/p_ak47_y.mdl"
p_from_v(const v[], out[], len)
{
	copy(out, len, v);
	new slash = -1;
	for (new c = 0; out[c]; c++) if (out[c] == '/') slash = c;
	if (out[slash + 1] != 'v' || out[slash + 2] != '_') { out[0] = 0; return 0; }
	out[slash + 1] = 'p';
	return slash + 1;
}

// p_ cu același nume ca v_, ca să se vadă skinul și pe HLTV
precache_hltv_p(const v[])
{
	if (!hltv_enabled()) return;
	new p[160], std[64], wname[32], rest[64], pos = p_from_v(v, p, charsmax(p));
	if (!pos || TrieKeyExists(g_ok, p)) return;
	if (g_lastIndex > MAX_MODEL_INDEX) { log_amx("[skins] prea multe modele (%d), fara p_ pentru %s", g_lastIndex, v); return; }
	if (!file_exists(p))
	{
		strtok(p[pos + 2], wname, charsmax(wname), rest, charsmax(rest), '_');
		replace(wname, charsmax(wname), ".mdl", "");
		map_weapon(wname, charsmax(wname));
		if (equal(wname, "mp5navy")) copy(wname, charsmax(wname), "mp5");
		formatex(std, charsmax(std), "models/p_%s.mdl", wname);
		if (!file_exists(std) || !copy_file(std, p)) { log_amx("[skins] nu pot face %s din %s", p, std); return; }
	}
	g_lastIndex = precache_model(p);
	TrieSetCell(g_ok, p, 1);
	g_pCount++;
}

bool:hltv_enabled()
{
	static checked, bool:on;
	if (!checked)
	{
		new path[160];
		get_configsdir(path, charsmax(path));
		add(path, charsmax(path), "/ipnet_skins_hltv.ini");
		on = bool:file_exists(path);
		checked = 1;
	}
	return on;
}

bool:copy_file(const from[], const to[])
{
	new size = file_size(from), done = 0, n, buf[1024];
	new a = fopen(from, "rb");
	if (!a) return false;
	new b = fopen(to, "wb");
	if (!b) { fclose(a); return false; }
	while (done < size)
	{
		n = fread_blocks(a, buf, min(sizeof buf, size - done), BLOCK_BYTE);
		if (n <= 0) break;
		fwrite_blocks(b, buf, n, BLOCK_BYTE);
		done += n;
	}
	fclose(a);
	fclose(b);
	if (done == size && file_size(to) == size) return true;
	delete_file(to);
	return false;
}

precache_bot_pool()
{
	new path[160], line[160];
	get_configsdir(path, charsmax(path));
	add(path, charsmax(path), "/ipnet_skins_bots.ini");
	new f = fopen(path, "rt");
	if (f)
	{
		while (!feof(f))
		{
			fgets(f, line, charsmax(line));
			trim(line);
			if (!line[0] || line[0] == ';' || line[0] == '/') continue;
			add_bot_model(line);
		}
		fclose(f);
	}
	else for (new i = 0; i < sizeof BOT_POOL; i++) add_bot_model(BOT_POOL[i]);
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
	g_pBotSayGap = register_cvar("ipnet_skins_bots_announce_gap", "90");
	register_srvcmd("ipnet_skins_status", "cmd_status");
	RegisterHam(Ham_Killed, "player", "fw_killed", 1);
	prepare_bot_skins();
	load_bot_skins();

	for (new i = 0; i < sizeof WEAPONS; i++) RegisterHam(Ham_Item_Deploy, WEAPONS[i], "fw_deploy", 1);
	RegisterHam(Ham_Spawn, "player", "fw_spawn", 1);
	register_event("CurWeapon", "ev_curweapon", "be", "1=1");
	register_forward(FM_PlayerPostThink, "fw_postthink", 1);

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

public ev_curweapon(id)
{
	if (is_user_alive(id)) enforce_skin(id);
}

public fw_postthink(id)
{
	if (id < 1 || id > 32 || !is_user_alive(id)) return FMRES_IGNORED;
	if (pev(id, pev_viewmodel) == g_seenV[id] && pev(id, pev_weaponmodel) == g_seenW[id]) return FMRES_IGNORED;
	enforce_skin(id);
	return FMRES_IGNORED;
}

enforce_skin(id)
{
	new model[4], ent = get_pdata_cbase(id, OFF_ACTIVE, 5);
	pev(id, pev_viewmodel2, model, charsmax(model));
	if (ent > 0 && pev_valid(ent) && model[0]) apply_weapon(id, ent);
	g_seenV[id] = pev(id, pev_viewmodel);
	g_seenW[id] = pev(id, pev_weaponmodel);
}

// nu scriem modelul daca e deja pus
set_model(id, field, const model[])
{
	new cur[160];
	pev(id, field, cur, charsmax(cur));
	if (!equal(cur, model)) set_pev(id, field, model);
}

apply_weapon(id, ent)
{
	if (!g_auth[id][0]) return;
	new key[48], model[160];
	new CsTeams:team = cs_get_user_team(id);
	if (team != CS_TEAM_T && team != CS_TEAM_CT) return;
	pev(id, pev_weaponmodel2, model, charsmax(model));
	if (contain(model, "shield") != -1) return;   // cu scut raman modelele de scut
	if (is_user_bot(id))
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		g_botUsed[id] |= (1 << cs_get_weapon_id(ent));
		formatex(key, charsmax(key), "%s|%d", name, cs_get_weapon_id(ent));
		if (TrieGetString(g_bv, key, model, charsmax(model))) set_model(id, pev_viewmodel2, model);
		if (TrieGetString(g_bp, key, model, charsmax(model))) set_model(id, pev_weaponmodel2, model);
		return;
	}
	formatex(key, charsmax(key), "%s|%d|%s", g_auth[id], cs_get_weapon_id(ent), team == CS_TEAM_T ? "T" : "CT");
	if (TrieGetString(g_v, key, model, charsmax(model)))
	{
		set_model(id, pev_viewmodel2, model);
		new p[160];
		if (p_from_v(model, p, charsmax(p)) && TrieKeyExists(g_ok, p)) set_model(id, pev_weaponmodel2, p);
	}
	if (TrieGetString(g_p, key, model, charsmax(model))) set_model(id, pev_weaponmodel2, model);
}

public fw_spawn(id)
{
	if (is_user_alive(id) && is_user_bot(id)) g_botUsed[id] = 0;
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
		map_weapon(wname, charsmax(wname));
		formatex(wfull, charsmax(wfull), "weapon_%s", wname);
		new wid = get_weaponid(wfull);
		if (wid <= 0) wid = map_weapon_id(wfull);
		if (wid <= 0) continue;
		p_from_v(g_bsV[i], p, charsmax(p));
		if (keep != i) copy(g_bsV[keep], 95, g_bsV[i]);
		g_bsWeapon[keep] = wid;
		g_bsP[keep][0] = 0;
		if (p[0] && TrieKeyExists(g_ok, p)) copy(g_bsP[keep], 95, p);
		strtoupper(wname);
		for (new c = 0; rest[c]; c++) if (rest[c] == '_') rest[c] = ' ';
		if (equal(rest, "0")) formatex(g_bsName[keep], 47, "%s | CS:GO", wname);
		else if (rest[0] && !isdigit(rest[0])) formatex(g_bsName[keep], 47, "%s | %s", wname, rest);
		else copy(g_bsName[keep], 47, wname);
		keep++;
	}
	g_bsCount = keep;
}

map_weapon(wname[], len)
{
	static const from[][] = { "mp5", "glock", "mac", "xm", "p250", "nova", "m4a4", "mp7", "mp9" };
	static const to[][] = { "mp5navy", "glock18", "mac10", "xm1014", "p228", "m3", "m4a1", "mp5navy", "tmp" };
	for (new i = 0; i < sizeof from; i++) if (equal(wname, from[i])) { copy(wname, len, to[i]); return; }
	static const knives[][] = { "bayonet", "bowie", "butterfly", "classic", "flip", "gut", "huntsman", "karambit",
		"m9", "navaja", "nomad", "paracord", "skeleton", "stiletto", "talon", "ursus" };
	for (new i = 0; i < sizeof knives; i++) if (equal(wname, knives[i])) { copy(wname, len, "knife"); return; }
}

map_weapon_id(const wfull[])
{
	// get_weaponid poate da 0 in plugin_init pentru unele arme; fallback pe tabela noastra
	for (new i = 0; i < sizeof WEAPONS; i++) if (equal(wfull, WEAPONS[i])) return get_weaponid(WEAPONS[i]);
	return 0;
}

// ce skinuri au ales botii pe hartile trecute: "nume <tab> id_arma <tab> v_model"
load_bot_skins()
{
	new path[160], line[200], name[32], w[8], v[96], key[48], p[96], rest[160];
	formatex(path, charsmax(path), "%s/botskins.tsv", g_dir);
	if (file_exists(path) && file_size(path) > 131072) { delete_file(path); return; }
	new f = fopen(path, "rt");
	if (!f) return;
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (!line[0]) continue;
		strtok(line, name, charsmax(name), rest, charsmax(rest), '^t');
		strtok(rest, w, charsmax(w), v, charsmax(v), '^t');
		if (!TrieKeyExists(g_ok, v)) continue;
		formatex(key, charsmax(key), "%s|%s", name, w);
		TrieSetString(g_bv, key, v);
		if (p_from_v(v, p, charsmax(p)) && TrieKeyExists(g_ok, p)) TrieSetString(g_bp, key, p);
		else TrieDeleteKey(g_bp, key);
	}
	fclose(f);
}

set_bot_skin(const name[], i)
{
	new key[48], path[160];
	formatex(key, charsmax(key), "%s|%d", name, g_bsWeapon[i]);
	TrieSetString(g_bv, key, g_bsV[i]);
	if (g_bsP[i][0]) TrieSetString(g_bp, key, g_bsP[i]);
	else TrieDeleteKey(g_bp, key);
	if (contain(name, "^t") != -1) return;
	formatex(path, charsmax(path), "%s/botskins.tsv", g_dir);
	new f = fopen(path, "at");
	if (!f) return;
	fprintf(f, "%s^t%d^t%s^n", name, g_bsWeapon[i], g_bsV[i]);
	fclose(f);
}

random_skin_for(w)
{
	new cand[MAX_BOTSKINS], nc = 0;
	for (new k = 0; k < g_bsCount; k++) if (g_bsWeapon[k] == w) cand[nc++] = k;
	return nc ? cand[random_num(0, nc - 1)] : -1;
}

is_pistol(w)
{
	return w == CSW_GLOCK18 || w == CSW_USP || w == CSW_DEAGLE || w == CSW_P228 || w == CSW_ELITE || w == CSW_FIVESEVEN;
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
	new name[32], key[48], cur[96], used = g_botUsed[id], i, say = -1, now = get_systime();
	// acelasi ritm ca in 1.4: sansa, pauza per bot si pauza intre boti, pentru orice craft
	if (random_num(1, 100) > get_pcvar_num(g_pBotChance)) return;
	if (g_botLast[id] && now - g_botLast[id] < get_pcvar_num(g_pBotGap)) return;
	if (now - g_botLastGlobal < get_pcvar_num(g_pBotGlobal)) return;
	new owned[31], no = 0;
	get_user_name(id, name, charsmax(name));

	// crafteaza cate un skin la fiecare moarte, pentru o arma folosita care nu are inca (primara > pistol > cutit)
	new best = -1, bestRank = 0, rank;
	for (new w = 1; w <= 30; w++)
	{
		if (!(used & (1 << w))) continue;
		formatex(key, charsmax(key), "%s|%d", name, w);
		if (TrieGetString(g_bv, key, cur, charsmax(cur))) { owned[no++] = w; continue; }
		rank = w == CSW_KNIFE ? 1 : (is_pistol(w) ? 2 : 3);
		if (rank <= bestRank || (i = random_skin_for(w)) == -1) continue;
		best = i;
		bestRank = rank;
	}
	if (best != -1) { set_bot_skin(name, best); say = best; }

	// are deja skin la tot ce a folosit: isi schimba unul
	if (say == -1 && no)
	{
		i = random_skin_for(owned[random_num(0, no - 1)]);
		if (i != -1)
		{
			formatex(key, charsmax(key), "%s|%d", name, g_bsWeapon[i]);
			TrieGetString(g_bv, key, cur, charsmax(cur));
			if (!equal(cur, g_bsV[i])) { set_bot_skin(name, i); say = i; }
		}
	}
	if (say == -1) return;
	g_botLast[id] = now;
	g_botLastGlobal = now;
	if (get_pcvar_num(g_pBotAnnounce) && now - g_botLastSay >= get_pcvar_num(g_pBotSayGap))
	{
		g_botLastSay = now;
		client_print(0, print_chat, "[IP-NET] %s a craftat skin-ul %s. Vrei si tu? Scrie /skins", name, g_bsName[say]);
	}
}

// cati boti vii au skin in mana chiar acum
public cmd_status()
{
	new players[32], num, id, v[96], p[96], bots = 0, sv = 0, sp = 0;
	get_players(players, num, "ad");
	for (new i = 0; i < num; i++)
	{
		id = players[i];
		if (!is_user_bot(id)) continue;
		pev(id, pev_viewmodel2, v, charsmax(v));
		pev(id, pev_weaponmodel2, p, charsmax(p));
		bots++;
		new bool:hv = bool:TrieKeyExists(g_ok, v), bool:hp = bool:TrieKeyExists(g_ok, p);
		if (hv) sv++;
		if (hp) sp++;
		if (!hv) server_print("[skins] fara skin: %s %s", v, p);
	}
	server_print("[skins] boti vii %d, cu skin %d, vizibil pe HLTV %d; skinuri boti %d, p_ %d, modele %d/512", bots, sv, sp, g_bsCount, g_pCount, g_maxIndex);
	return PLUGIN_HANDLED;
}
