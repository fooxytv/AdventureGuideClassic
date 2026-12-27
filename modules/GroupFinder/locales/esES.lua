-- Spanish, for both the European and the Latin American client. Machine
-- translated and not yet checked by a Spanish speaker: corrections are welcome.
--
-- One line each, KEY = "text", with the same %s and %d as the English where
-- the string is used. ci/scripts/check_locales.py checks that.

local _, ns = ...

local locale = GetLocale()
if locale ~= "esES" and locale ~= "esMX" then
	return
end

ns.strings = {
	-- The addon's own strings.
	LFGMODERN_APPLIED = "Apuntado",
	LFGMODERN_AUTO_ACCEPT = "Aceptar invitaciones de los grupos a los que me he apuntado",
	LFGMODERN_AUTO_ACCEPTED = "LFGModern: invitación de %s aceptada; te habías apuntado a su grupo.",
	LFGMODERN_AUTO_ACCEPT_LEVELS = "Niveles de la aceptación automática",
	LFGMODERN_AUTO_ACCEPT_LEVELS_TIP = "La aceptación automática solo invita a jugadores entre estos niveles. Los demás que se apunten esperan a que los invites o los rechaces.\n\nVacío significa sin límite. Mientras la aceptación automática esté marcada, los jugadores con LFGModern ven este intervalo en tu anuncio.",
	LFGMODERN_AUTO_ACCEPT_RANGE = "Aceptación automática: niveles %s",
	LFGMODERN_AUTO_ACCEPT_SIGN_UPS_TIP = "Los jugadores que se apuntan con LFGModern reciben la invitación al momento, mientras haya sitio en el grupo. Los susurros siguen esperando tu decisión.\n\nSe desmarca cuando se retira el anuncio.",
	LFGMODERN_AUTO_ACCEPT_TIP = "Para cuando te unes a un grupo.\n\nDesactivado: cuando te invita un líder al que te has apuntado, se abre la ventana de invitación con tus funciones marcadas y haces clic en Aceptar.\n\nActivado: te unes al momento, con las funciones con las que te apuntaste, y el chat lo indica.\n\nLas invitaciones de alguien a quien no te has apuntado siempre preguntan.",
	LFGMODERN_AUTO_REMOVE = "Expulsar a los jugadores invitados automáticamente con un nivel incorrecto",
	LFGMODERN_AUTO_REMOVE_TIP = "Para cuando lideras un grupo con la aceptación automática marcada.\n\nLa aceptación automática se guía por el nivel que indica la solicitud. Cuando el jugador se ha unido, el juego muestra su nivel real.\n\nDesactivado: si queda fuera de tu rango de niveles, se te pregunta si quieres expulsarlo.\n\nActivado: se le expulsa al momento, y el chat indica a quién y por qué.\n\nLos jugadores a los que invitas tú nunca son expulsados.",
	LFGMODERN_CANCEL_SIGN_UP = "Cancelar solicitud",
	LFGMODERN_CLICK_TO_LOOK_UP = "<Clic para consultar nivel y ubicación>",
	LFGMODERN_CONVERT_TO_RAID_WARNING = "Tu grupo está lleno. ¿Convertirlo en banda e invitar a %s?\n\nEn una banda la mayoría de las misiones no cuentan, y es posible que las mazmorras de cinco jugadores no os dejen entrar.",
	LFGMODERN_FIND_PLAYERS = "Buscar jugadores",
	LFGMODERN_GROUPS_ONLY = "Solo grupos",
	LFGMODERN_INVITE_DECLINED = "Rechazada",
	LFGMODERN_IN_GROUP = "En un grupo",
	LFGMODERN_KEEP = "Mantener",
	LFGMODERN_LEVEL_SHORT = "Niv.",
	LFGMODERN_LISTING_EXPIRED = "Tu anuncio ha caducado y los demás jugadores ya no lo ven.\n\n¿Publicarlo de nuevo?",
	LFGMODERN_LIST_AGAIN = "Publicar de nuevo",
	LFGMODERN_MEMBER_COUNT = "%d en el grupo",
	LFGMODERN_MINUTES_AGO = "hace %d min",
	LFGMODERN_NEARBY = "Cerca",
	LFGMODERN_NEARBY_TOOLTIP = "Mostrar solo los grupos y jugadores de la zona en la que estás.",
	LFGMODERN_NO_REQUESTS = "Aún no hay solicitudes. Los jugadores que te susurren aparecerán aquí.",
	LFGMODERN_ONE_CLICK = "Apuntarse con un clic",
	LFGMODERN_ONE_CLICK_TIP = "Para cuando te unes a un grupo.\n\nDesactivado: Apuntarse abre una ventana para elegir tus funciones y añadir una nota.\n\nActivado: Apuntarse envía al momento, con las funciones que usaste la última vez y sin nota.",
	LFGMODERN_ONLY_LEADER_INVITES = "Solo el líder del grupo puede invitar.",
	LFGMODERN_OUT_OF_RANGE_ASK = "%s es de nivel %d, fuera de tu rango de aceptación automática (%s).\n\n¿Expulsarlo del grupo?",
	LFGMODERN_OUT_OF_RANGE_REMOVED = "LFGModern: %s expulsado (nivel %d, fuera de tu rango de aceptación automática: %s).",
	LFGMODERN_OUT_OF_RANGE_SAID = "LFGModern: %s es de nivel %d, fuera de tu rango de aceptación automática (%s).",
	LFGMODERN_PLAYERS_ONLY = "Solo jugadores",
	LFGMODERN_REQUESTS_COUNT = "Solicitudes (%d)",
	LFGMODERN_RIGHT_CLICK_OPTIONS = "<Clic derecho para ver opciones>",
	LFGMODERN_ROLE_FILTER_DAMAGER = "Muestra jugadores que infligen daño y grupos que aún necesitan daño.",
	LFGMODERN_ROLE_FILTER_HEALER = "Muestra jugadores que pueden sanar y grupos que aún necesitan un sanador.",
	LFGMODERN_ROLE_FILTER_TANK = "Muestra jugadores que pueden hacer de tanque y grupos que aún necesitan un tanque.",
	LFGMODERN_SHOW_EVERYONE = "Todos",
	LFGMODERN_SIGNED_UP = "Apuntado con LFGModern",
	LFGMODERN_SIGN_UP_NOTE = "Nota (opcional)",
	LFGMODERN_SIGN_UP_NOT_SENT = "LFGModern: tu solicitud a %s no se ha enviado. Selecciona el grupo e inténtalo de nuevo.",
	LFGMODERN_TEST_ADDED = "LFGModern: se han añadido %d solicitudes inventadas a tu lista. No son jugadores reales, así que invitar a una falla.",
	LFGMODERN_TEST_NEEDS_LISTING = "LFGModern: publica primero un grupo y después /lfgmodern test le añade solicitudes inventadas.",

	-- Words the game has on newer clients. Used only where this client has none.
	CONVERT = "Convertir",
	ITEM_LEVEL_ABBR = "NdO",
	LFGLIST_NAME = "Grupos ya creados",
	LFG_LIST_APP_DECLINED = "Rechazada",
	LFG_LIST_APP_INVITED = "Invitado",
	LFG_LIST_AUTO_ACCEPT = "Aceptar automáticamente",
	PLAYER_OFFLINE = "Desconectado",
	REMOVE = "Expulsar",
	SEND_MESSAGE = "Enviar mensaje",
	SIGN_UP = "Apuntarse",
	START_A_GROUP = "Crear un grupo",
	UNLIST_MY_GROUP = "Retirar mi grupo",
}
