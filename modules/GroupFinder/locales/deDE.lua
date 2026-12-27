-- German. Machine translated and not yet checked by a German speaker:
-- corrections are welcome.
--
-- One line each, KEY = "text", with the same %s and %d as the English where
-- the string is used. ci/scripts/check_locales.py checks that.

local _, ns = ...

if GetLocale() ~= "deDE" then
	return
end

ns.strings = {
	-- The addon's own strings.
	LFGMODERN_APPLIED = "Angemeldet",
	LFGMODERN_AUTO_ACCEPT = "Einladungen von Gruppen annehmen, bei denen ich mich angemeldet habe",
	LFGMODERN_AUTO_ACCEPTED = "LFGModern: Einladung von %s angenommen, bei dessen Gruppe du dich angemeldet hast.",
	LFGMODERN_AUTO_ACCEPT_LEVELS = "Stufen für automatisches Annehmen",
	LFGMODERN_AUTO_ACCEPT_LEVELS_TIP = "Automatisches Annehmen lädt nur Spieler zwischen diesen Stufen ein. Alle anderen, die sich anmelden, warten, bis du sie einlädst oder ablehnst.\n\nLeer bedeutet keine Grenze. Solange Automatisches Annehmen angehakt ist, sehen Spieler mit LFGModern diesen Bereich an deinem Eintrag.",
	LFGMODERN_AUTO_ACCEPT_RANGE = "Automatisches Annehmen: Stufen %s",
	LFGMODERN_AUTO_ACCEPT_SIGN_UPS_TIP = "Spieler, die sich mit LFGModern anmelden, werden sofort eingeladen, solange die Gruppe Platz hat. Flüsternachrichten warten weiterhin auf dich.\n\nDas Häkchen verschwindet, sobald der Eintrag entfernt wird.",
	LFGMODERN_AUTO_ACCEPT_TIP = "Für den Beitritt zu einer Gruppe.\n\nAus: Lädt dich ein Anführer ein, bei dem du dich angemeldet hast, öffnet sich das Einladungsfenster mit deinen Rollen angehakt, und du klickst auf Annehmen.\n\nAn: Du trittst sofort bei, mit den Rollen deiner Anmeldung, und der Chat meldet es.\n\nEinladungen von allen, bei denen du dich nicht angemeldet hast, fragen immer nach.",
	LFGMODERN_AUTO_REMOVE = "Spieler entfernen, die mit falscher Stufe automatisch eingeladen wurden",
	LFGMODERN_AUTO_REMOVE_TIP = "Für das Anführen einer Gruppe mit aktiviertem automatischem Annehmen.\n\nAutomatisches Annehmen richtet sich nach der Stufe, die eine Anmeldung nennt. Sobald der Spieler beigetreten ist, zeigt das Spiel seine tatsächliche Stufe.\n\nAus: Liegt sie außerhalb deines Stufenbereichs, wirst du gefragt, ob er entfernt werden soll.\n\nAn: Er wird sofort entfernt, und der Chat nennt, wen und warum.\n\nSpieler, die du selbst einlädst, werden nie entfernt.",
	LFGMODERN_CANCEL_SIGN_UP = "Anmeldung zurückziehen",
	LFGMODERN_CLICK_TO_LOOK_UP = "<Klicken, um Stufe und Aufenthaltsort nachzuschlagen>",
	LFGMODERN_CONVERT_TO_RAID_WARNING = "Deine Gruppe ist voll. In einen Schlachtzug umwandeln und %s einladen?\n\nIn einem Schlachtzug zählen die meisten Quests nicht, und Dungeons für fünf Spieler lassen euch möglicherweise nicht hinein.",
	LFGMODERN_FIND_PLAYERS = "Spieler suchen",
	LFGMODERN_GROUPS_ONLY = "Nur Gruppen",
	LFGMODERN_INVITE_DECLINED = "Abgelehnt",
	LFGMODERN_IN_GROUP = "In einer Gruppe",
	LFGMODERN_KEEP = "Behalten",
	LFGMODERN_LEVEL_SHORT = "St.",
	LFGMODERN_LISTING_EXPIRED = "Dein Eintrag ist abgelaufen und wird anderen Spielern nicht mehr angezeigt.\n\nErneut eintragen?",
	LFGMODERN_LIST_AGAIN = "Erneut eintragen",
	LFGMODERN_MEMBER_COUNT = "%d in der Gruppe",
	LFGMODERN_MINUTES_AGO = "vor %d Min.",
	LFGMODERN_NEARBY = "In der Nähe",
	LFGMODERN_NEARBY_TOOLTIP = "Nur Gruppen und Spieler in der Zone anzeigen, in der du dich befindest.",
	LFGMODERN_NO_REQUESTS = "Noch keine Anfragen. Spieler, die dich anflüstern, erscheinen hier.",
	LFGMODERN_ONE_CLICK = "Mit einem Klick anmelden",
	LFGMODERN_ONE_CLICK_TIP = "Für den Beitritt zu einer Gruppe.\n\nAus: Anmelden öffnet ein Fenster, in dem du deine Rollen wählst und eine Notiz hinzufügst.\n\nAn: Anmelden sendet sofort, mit den zuletzt verwendeten Rollen und ohne Notiz.",
	LFGMODERN_ONLY_LEADER_INVITES = "Nur der Gruppenanführer kann einladen.",
	LFGMODERN_OUT_OF_RANGE_ASK = "%s ist Stufe %d und damit außerhalb deines Bereichs für automatisches Annehmen (%s).\n\nAus der Gruppe entfernen?",
	LFGMODERN_OUT_OF_RANGE_REMOVED = "LFGModern: %s entfernt (Stufe %d, außerhalb deines Bereichs für automatisches Annehmen: %s).",
	LFGMODERN_OUT_OF_RANGE_SAID = "LFGModern: %s ist Stufe %d und damit außerhalb deines Bereichs für automatisches Annehmen (%s).",
	LFGMODERN_PLAYERS_ONLY = "Nur Spieler",
	LFGMODERN_REQUESTS_COUNT = "Anfragen (%d)",
	LFGMODERN_RIGHT_CLICK_OPTIONS = "<Rechtsklick für Optionen>",
	LFGMODERN_ROLE_FILTER_DAMAGER = "Zeigt Spieler, die Schaden verursachen, und Gruppen, die noch Schadensverursacher brauchen.",
	LFGMODERN_ROLE_FILTER_HEALER = "Zeigt Spieler, die heilen können, und Gruppen, die noch einen Heiler brauchen.",
	LFGMODERN_ROLE_FILTER_TANK = "Zeigt Spieler, die tanken können, und Gruppen, die noch einen Tank brauchen.",
	LFGMODERN_SHOW_EVERYONE = "Alle",
	LFGMODERN_SIGNED_UP = "Mit LFGModern angemeldet",
	LFGMODERN_SIGN_UP_NOTE = "Notiz (optional)",
	LFGMODERN_SIGN_UP_NOT_SENT = "LFGModern: Deine Anmeldung bei %s wurde nicht gesendet. Wähle die Gruppe aus und versuche es erneut.",
	LFGMODERN_TEST_ADDED = "LFGModern: %d erfundene Anfragen zu deiner Liste hinzugefügt. Es sind keine echten Spieler, eine Einladung schlägt also fehl.",
	LFGMODERN_TEST_NEEDS_LISTING = "LFGModern: Trage zuerst eine Gruppe ein, dann fügt /lfgmodern test erfundene Anfragen hinzu.",

	-- Words the game has on newer clients. Used only where this client has none.
	CONVERT = "Umwandeln",
	ITEM_LEVEL_ABBR = "GS",
	LFGLIST_NAME = "Organisierte Gruppen",
	LFG_LIST_APP_DECLINED = "Abgelehnt",
	LFG_LIST_APP_INVITED = "Eingeladen",
	LFG_LIST_AUTO_ACCEPT = "Automatisch annehmen",
	PLAYER_OFFLINE = "Offline",
	REMOVE = "Entfernen",
	SEND_MESSAGE = "Nachricht senden",
	SIGN_UP = "Anmelden",
	START_A_GROUP = "Gruppe gründen",
	UNLIST_MY_GROUP = "Eintrag entfernen",
}
