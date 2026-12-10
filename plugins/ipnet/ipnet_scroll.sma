/* IP-NET Scroll — mesaje care ruleaza pe ecran (HUD) + in chat
 *
 * Mesajele vin din:
 *   configs/ipnet_scroll.ini   un mesaj pe linie (fara diacritice, HUD-ul CS 1.6 nu le afiseaza)
 *   configs/ipnet_events.ini   evenimentele, DOAR cele ale serverului curent
 *                              (serverul se afla dupa hostport: 27015 classic, 27016 xmax, 27017 classy)
 *
 * Cvar-uri: ipnet_scroll 1 (pornit), ipnet_scroll_freq 100 (secunde intre mesaje),
 *           ipnet_scroll_speed 0.12 (secunde per litera), ipnet_scroll_chat 1 (scrie si in chat)
 * Comanda server: ipnet_scroll_reload
 */
#include <amxmodx>
#include <amxmisc>

#define PLUGIN  "IP-NET Scroll"
#define VERSION "1.0"
#define AUTHOR  "IP-NET"

#define MAX_MSG 24
#define MSG_LEN 190
#define WINDOW 56
#define TASK_SCROLL 51200

new g_msg[MAX_MSG][MSG_LEN];
new g_count, g_next;
new g_text[MSG_LEN + WINDOW * 2 + 2];
new g_pos, g_len;
new g_pOn, g_pFreq, g_pSpeed, g_pChat;
new g_sync;
new g_server[16];

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	g_pOn = register_cvar("ipnet_scroll", "1");
	g_pFreq = register_cvar("ipnet_scroll_freq", "100");
	g_pSpeed = register_cvar("ipnet_scroll_speed", "0.12");
	g_pChat = register_cvar("ipnet_scroll_chat", "1");
	register_srvcmd("ipnet_scroll_reload", "cmd_reload");
	g_sync = CreateHudSyncObj();
}

public plugin_cfg()
{
	new port = get_cvar_num("hostport");
	if (port == 27016) copy(g_server, charsmax(g_server), "xmax");
	else if (port == 27017) copy(g_server, charsmax(g_server), "classy");
	else copy(g_server, charsmax(g_server), "classic");
	load_messages();
	set_task(30.0, "start_next");
}

public cmd_reload()
{
	load_messages();
	server_print("[IP-NET Scroll] %d mesaje pentru serverul %s", g_count, g_server);
	return PLUGIN_HANDLED;
}

load_messages()
{
	g_count = 0;
	g_next = 0;
	new dir[128], path[160], line[MSG_LEN];
	get_configsdir(dir, charsmax(dir));

	formatex(path, charsmax(path), "%s/ipnet_scroll.ini", dir);
	new f = fopen(path, "rt");
	if (f)
	{
		while (!feof(f) && g_count < MAX_MSG)
		{
			fgets(f, line, charsmax(line));
			trim(line);
			if (!line[0] || line[0] == ';' || (line[0] == '/' && line[1] == '/')) continue;
			copy(g_msg[g_count++], MSG_LEN - 1, line);
		}
		fclose(f);
	}

	// evenimente: "tip server zi(0=duminica) HH:MM durata_minute"
	formatex(path, charsmax(path), "%s/ipnet_events.ini", dir);
	f = fopen(path, "rt");
	if (!f) return;
	new type[16], srv[16], day[4], hour[8], dur[8];
	new const DAYS[][] = { "duminica", "luni", "marti", "miercuri", "joi", "vineri", "sambata" };
	while (!feof(f) && g_count < MAX_MSG)
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (!line[0] || line[0] == ';') continue;
		parse(line, type, charsmax(type), srv, charsmax(srv), day, charsmax(day), hour, charsmax(hour), dur, charsmax(dur));
		if (!equali(srv, g_server)) continue;
		new d = str_to_num(day);
		if (d < 0 || d > 6) continue;
		new mins = str_to_num(dur);
		if (equali(type, "community"))
			formatex(g_msg[g_count++], MSG_LEN - 1, "Eveniment: SEARA COMUNITATII in fiecare %s la %s (%d min) - top 3 la kill-uri primesc 300/200/100 credite! Scrie /evenimente", DAYS[d], hour, mins);
		else if (equali(type, "deagle"))
			formatex(g_msg[g_count++], MSG_LEN - 1, "Eveniment: DEAGLE ONLY in fiecare %s la %s (%d min) - doar Deagle + cutit, conteaza doar headshot-ul! Scrie /evenimente", DAYS[d], hour, mins);
		else if (equali(type, "turneu"))
			formatex(g_msg[g_count++], MSG_LEN - 1, "Eveniment: TURNEU 2v2 in fiecare %s la %s - inscrie-te cu /turneu, castigatorii primesc VIP 30 de zile! Scrie /evenimente", DAYS[d], hour);
	}
	fclose(f);
}

public start_next()
{
	if (!get_pcvar_num(g_pOn) || !g_count)
	{
		set_task(30.0, "start_next");
		return;
	}
	if (g_next >= g_count) g_next = 0;
	new msg[MSG_LEN];
	copy(msg, charsmax(msg), g_msg[g_next++]);

	if (get_pcvar_num(g_pChat))
		client_print(0, print_chat, "[IP-NET] %s", msg);

	// textul cu spatii in fata si in spate, ca sa intre si sa iasa din ecran
	new pad[WINDOW + 1];
	arrayset(pad, ' ', WINDOW);
	pad[WINDOW] = 0;
	formatex(g_text, charsmax(g_text), "%s%s%s", pad, msg, pad);
	g_len = strlen(g_text);
	g_pos = 0;
	new Float:speed = get_pcvar_float(g_pSpeed);
	if (speed < 0.05) speed = 0.05;
	set_task(speed, "scroll_step", TASK_SCROLL, _, _, "b");
}

public scroll_step()
{
	if (g_pos + WINDOW > g_len)
	{
		remove_task(TASK_SCROLL);
		new Float:freq = get_pcvar_float(g_pFreq);
		if (freq < 20.0) freq = 20.0;
		set_task(freq, "start_next");
		return;
	}
	new part[WINDOW + 1];
	copy(part, WINDOW, g_text[g_pos]);
	g_pos++;
	set_hudmessage(255, 60, 60, 0.03, 0.90, 0, 0.0, get_pcvar_float(g_pSpeed) + 0.1, 0.0, 0.0, -1);
	ShowSyncHudMsg(0, g_sync, "%s", part);
}
