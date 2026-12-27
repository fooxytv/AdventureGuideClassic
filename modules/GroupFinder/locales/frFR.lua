-- French. Machine translated and not yet checked by a French speaker:
-- corrections are welcome.
--
-- One line each, KEY = "text", with the same %s and %d as the English where
-- the string is used. ci/scripts/check_locales.py checks that.

local _, ns = ...

if GetLocale() ~= "frFR" then
	return
end

ns.strings = {
	-- The addon's own strings.
	LFGMODERN_APPLIED = "Inscrit",
	LFGMODERN_AUTO_ACCEPT = "Accepter les invitations des groupes auxquels je me suis inscrit",
	LFGMODERN_AUTO_ACCEPTED = "LFGModern : invitation de %s acceptée, vous étiez inscrit à son groupe.",
	LFGMODERN_AUTO_ACCEPT_LEVELS = "Niveaux de l'acceptation automatique",
	LFGMODERN_AUTO_ACCEPT_LEVELS_TIP = "L'acceptation automatique n'invite que les joueurs entre ces niveaux. Les autres inscrits attendent que vous les invitiez ou les refusiez.\n\nVide signifie aucune limite. Tant que l'acceptation automatique est cochée, les joueurs qui ont LFGModern voient cette fourchette sur votre annonce.",
	LFGMODERN_AUTO_ACCEPT_RANGE = "Acceptation automatique : niveaux %s",
	LFGMODERN_AUTO_ACCEPT_SIGN_UPS_TIP = "Les joueurs qui s'inscrivent avec LFGModern sont invités aussitôt, tant que le groupe a de la place. Les chuchotements attendent toujours votre décision.\n\nSe décoche quand l'annonce est retirée.",
	LFGMODERN_AUTO_ACCEPT_TIP = "Pour rejoindre un groupe.\n\nDésactivé : quand un chef auprès duquel vous êtes inscrit vous invite, la fenêtre d'invitation s'ouvre avec vos rôles cochés, et vous cliquez sur Accepter.\n\nActivé : vous rejoignez aussitôt le groupe, avec les rôles de votre inscription, et la discussion l'indique.\n\nLes invitations de quelqu'un auprès de qui vous n'êtes pas inscrit demandent toujours confirmation.",
	LFGMODERN_AUTO_REMOVE = "Exclure les joueurs invités automatiquement au mauvais niveau",
	LFGMODERN_AUTO_REMOVE_TIP = "Pour diriger un groupe avec l'acceptation automatique cochée.\n\nL'acceptation automatique se fie au niveau indiqué par l'inscription. Une fois le joueur dans le groupe, le jeu affiche son niveau réel.\n\nDésactivé : s'il est hors de votre tranche de niveaux, on vous demande s'il faut l'exclure.\n\nActivé : il est exclu aussitôt, et la discussion indique qui et pourquoi.\n\nLes joueurs que vous invitez vous-même ne sont jamais exclus.",
	LFGMODERN_CANCEL_SIGN_UP = "Annuler l'inscription",
	LFGMODERN_CLICK_TO_LOOK_UP = "<Cliquer pour chercher le niveau et la position>",
	LFGMODERN_CONVERT_TO_RAID_WARNING = "Votre groupe est complet. Le convertir en raid et inviter %s ?\n\nEn raid, la plupart des quêtes ne sont pas validées, et les donjons à cinq joueurs peuvent vous refuser l'entrée.",
	LFGMODERN_FIND_PLAYERS = "Chercher des joueurs",
	LFGMODERN_GROUPS_ONLY = "Groupes seuls",
	LFGMODERN_INVITE_DECLINED = "Refusé",
	LFGMODERN_IN_GROUP = "Dans un groupe",
	LFGMODERN_KEEP = "Garder",
	LFGMODERN_LEVEL_SHORT = "Niv.",
	LFGMODERN_LISTING_EXPIRED = "Votre annonce a expiré et n'est plus visible des autres joueurs.\n\nLa publier à nouveau ?",
	LFGMODERN_LIST_AGAIN = "Republier",
	LFGMODERN_MEMBER_COUNT = "%d dans le groupe",
	LFGMODERN_MINUTES_AGO = "il y a %d min",
	LFGMODERN_NEARBY = "À proximité",
	LFGMODERN_NEARBY_TOOLTIP = "N'afficher que les groupes et les joueurs de la zone où vous vous trouvez.",
	LFGMODERN_NO_REQUESTS = "Aucune demande pour l'instant. Les joueurs qui vous chuchotent apparaîtront ici.",
	LFGMODERN_ONE_CLICK = "S'inscrire en un clic",
	LFGMODERN_ONE_CLICK_TIP = "Pour rejoindre un groupe.\n\nDésactivé : S'inscrire ouvre une fenêtre pour choisir vos rôles et ajouter une note.\n\nActivé : S'inscrire envoie aussitôt, avec les rôles utilisés la dernière fois et sans note.",
	LFGMODERN_ONLY_LEADER_INVITES = "Seul le chef de groupe peut inviter.",
	LFGMODERN_OUT_OF_RANGE_ASK = "%s est de niveau %d, hors de votre tranche d'acceptation automatique (%s).\n\nL'exclure du groupe ?",
	LFGMODERN_OUT_OF_RANGE_REMOVED = "LFGModern : %s exclu (niveau %d, hors de votre tranche d'acceptation automatique : %s).",
	LFGMODERN_OUT_OF_RANGE_SAID = "LFGModern : %s est de niveau %d, hors de votre tranche d'acceptation automatique (%s).",
	LFGMODERN_PLAYERS_ONLY = "Joueurs seuls",
	LFGMODERN_REQUESTS_COUNT = "Demandes (%d)",
	LFGMODERN_RIGHT_CLICK_OPTIONS = "<Clic droit pour les options>",
	LFGMODERN_ROLE_FILTER_DAMAGER = "Affiche les joueurs qui infligent des dégâts, et les groupes qui cherchent encore des dégâts.",
	LFGMODERN_ROLE_FILTER_HEALER = "Affiche les joueurs qui peuvent soigner, et les groupes qui cherchent encore un soigneur.",
	LFGMODERN_ROLE_FILTER_TANK = "Affiche les joueurs qui peuvent tanker, et les groupes qui cherchent encore un tank.",
	LFGMODERN_SHOW_EVERYONE = "Tout le monde",
	LFGMODERN_SIGNED_UP = "Inscrit avec LFGModern",
	LFGMODERN_SIGN_UP_NOTE = "Note (facultative)",
	LFGMODERN_SIGN_UP_NOT_SENT = "LFGModern : votre inscription auprès de %s n'a pas été envoyée. Sélectionnez le groupe et réessayez.",
	LFGMODERN_TEST_ADDED = "LFGModern : %d demandes fictives ajoutées à votre liste. Ce ne sont pas de vrais joueurs, en inviter une échoue donc.",
	LFGMODERN_TEST_NEEDS_LISTING = "LFGModern : publiez d'abord un groupe, puis /lfgmodern test y ajoute des demandes fictives.",

	-- Words the game has on newer clients. Used only where this client has none.
	CONVERT = "Convertir",
	ITEM_LEVEL_ABBR = "iNiv",
	LFGLIST_NAME = "Groupes prédéfinis",
	LFG_LIST_APP_DECLINED = "Refusé",
	LFG_LIST_APP_INVITED = "Invité",
	LFG_LIST_AUTO_ACCEPT = "Acceptation automatique",
	PLAYER_OFFLINE = "Hors ligne",
	REMOVE = "Exclure",
	SEND_MESSAGE = "Envoyer un message",
	SIGN_UP = "S'inscrire",
	START_A_GROUP = "Créer un groupe",
	UNLIST_MY_GROUP = "Retirer mon groupe",
}
