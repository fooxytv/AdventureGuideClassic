-- Russian. Machine translated and not yet checked by a Russian speaker:
-- corrections are welcome.
--
-- One line each, KEY = "text", with the same %s and %d as the English where
-- the string is used. ci/scripts/check_locales.py checks that.

local _, ns = ...

if GetLocale() ~= "ruRU" then
	return
end

ns.strings = {
	-- The addon's own strings.
	LFGMODERN_APPLIED = "Заявка подана",
	LFGMODERN_AUTO_ACCEPT = "Принимать приглашения от групп, в которые я подал заявку",
	LFGMODERN_AUTO_ACCEPTED = "LFGModern: принято приглашение от игрока %s, в группу которого вы подали заявку.",
	LFGMODERN_AUTO_ACCEPT_LEVELS = "Уровни для автоприёма",
	LFGMODERN_AUTO_ACCEPT_LEVELS_TIP = "Автоприём приглашает только игроков между этими уровнями. Остальные подавшие заявку ждут, пока вы их пригласите или отклоните.\n\nПустое поле означает отсутствие ограничения. Пока автоприём включён, игроки с LFGModern видят этот диапазон в вашем объявлении.",
	LFGMODERN_AUTO_ACCEPT_RANGE = "Автоприём: уровни %s",
	LFGMODERN_AUTO_ACCEPT_SIGN_UPS_TIP = "Игроки, подавшие заявку через LFGModern, приглашаются сразу, пока в группе есть место. Сообщения шёпотом по-прежнему ждут вашего решения.\n\nФлажок снимается сам, когда объявление убирается.",
	LFGMODERN_AUTO_ACCEPT_TIP = "Для вступления в группу.\n\nВыкл.: когда вас приглашает лидер, которому вы подали заявку, открывается окно приглашения с отмеченными ролями, и вы нажимаете «Принять».\n\nВкл.: вы вступаете сразу, с ролями из заявки, и чат сообщает об этом.\n\nПриглашения от тех, кому вы заявку не подавали, всегда требуют подтверждения.",
	LFGMODERN_AUTO_REMOVE = "Исключать игроков, приглашённых автоприёмом с неверным уровнем",
	LFGMODERN_AUTO_REMOVE_TIP = "Для лидера группы с включённым автоприёмом.\n\nАвтоприём опирается на уровень, указанный в заявке. Когда игрок вступил, игра показывает его настоящий уровень.\n\nВыкл.: если он вне вашего диапазона уровней, вас спросят, исключить ли его.\n\nВкл.: он исключается сразу, а чат сообщает, кто и почему.\n\nИгроки, которых вы пригласили сами, никогда не исключаются.",
	LFGMODERN_CANCEL_SIGN_UP = "Отозвать заявку",
	LFGMODERN_CLICK_TO_LOOK_UP = "<Щёлкните, чтобы узнать уровень и местоположение>",
	LFGMODERN_CONVERT_TO_RAID_WARNING = "Ваша группа заполнена. Преобразовать её в рейд и пригласить игрока %s?\n\nВ рейде большинство заданий не засчитывается, а подземелья на пять игроков могут вас не впустить.",
	LFGMODERN_FIND_PLAYERS = "Найти игроков",
	LFGMODERN_GROUPS_ONLY = "Только группы",
	LFGMODERN_INVITE_DECLINED = "Отклонено",
	LFGMODERN_IN_GROUP = "В группе",
	LFGMODERN_KEEP = "Оставить",
	LFGMODERN_LEVEL_SHORT = "Ур.",
	LFGMODERN_LISTING_EXPIRED = "Срок вашего объявления истёк, и другие игроки его больше не видят.\n\nРазместить снова?",
	LFGMODERN_LIST_AGAIN = "Разместить снова",
	LFGMODERN_MEMBER_COUNT = "%d в группе",
	LFGMODERN_MINUTES_AGO = "%d мин назад",
	LFGMODERN_NEARBY = "Рядом",
	LFGMODERN_NEARBY_TOOLTIP = "Показывать только группы и игроков в зоне, где вы находитесь.",
	LFGMODERN_NO_REQUESTS = "Запросов пока нет. Игроки, написавшие вам шёпотом, появятся здесь.",
	LFGMODERN_ONE_CLICK = "Подавать заявку одним щелчком",
	LFGMODERN_ONE_CLICK_TIP = "Для вступления в группу.\n\nВыкл.: «Подать заявку» открывает окно, где вы выбираете роли и добавляете заметку.\n\nВкл.: заявка отправляется сразу, с ролями, выбранными в прошлый раз, и без заметки.",
	LFGMODERN_ONLY_LEADER_INVITES = "Приглашать может только лидер группы.",
	LFGMODERN_OUT_OF_RANGE_ASK = "%s имеет уровень %d, вне вашего диапазона автоприёма (%s).\n\nИсключить из группы?",
	LFGMODERN_OUT_OF_RANGE_REMOVED = "LFGModern: %s исключён (уровень %d, вне вашего диапазона автоприёма: %s).",
	LFGMODERN_OUT_OF_RANGE_SAID = "LFGModern: %s имеет уровень %d, вне вашего диапазона автоприёма (%s).",
	LFGMODERN_PLAYERS_ONLY = "Только игроки",
	LFGMODERN_REQUESTS_COUNT = "Запросы (%d)",
	LFGMODERN_RIGHT_CLICK_OPTIONS = "<Щёлкните правой кнопкой для выбора действий>",
	LFGMODERN_ROLE_FILTER_DAMAGER = "Показывает игроков, наносящих урон, и группы, которым ещё нужны бойцы.",
	LFGMODERN_ROLE_FILTER_HEALER = "Показывает игроков, способных лечить, и группы, которым ещё нужен лекарь.",
	LFGMODERN_ROLE_FILTER_TANK = "Показывает игроков, способных танковать, и группы, которым ещё нужен танк.",
	LFGMODERN_SHOW_EVERYONE = "Все",
	LFGMODERN_SIGNED_UP = "Заявка через LFGModern",
	LFGMODERN_SIGN_UP_NOTE = "Заметка (необязательно)",
	LFGMODERN_SIGN_UP_NOT_SENT = "LFGModern: ваша заявка игроку %s не отправлена. Выберите группу и попробуйте снова.",
	LFGMODERN_TEST_ADDED = "LFGModern: в ваш список добавлено выдуманных запросов: %d. Это не настоящие игроки, поэтому приглашение не сработает.",
	LFGMODERN_TEST_NEEDS_LISTING = "LFGModern: сначала разместите группу, затем /lfgmodern test добавит к ней выдуманные запросы.",

	-- Words the game has on newer clients. Used only where this client has none.
	CONVERT = "Преобразовать",
	ITEM_LEVEL_ABBR = "УП",
	LFGLIST_NAME = "Заранее собранные группы",
	LFG_LIST_APP_DECLINED = "Отклонено",
	LFG_LIST_APP_INVITED = "Приглашён",
	LFG_LIST_AUTO_ACCEPT = "Автоприём",
	PLAYER_OFFLINE = "Не в сети",
	REMOVE = "Исключить",
	SEND_MESSAGE = "Отправить сообщение",
	SIGN_UP = "Подать заявку",
	START_A_GROUP = "Создать группу",
	UNLIST_MY_GROUP = "Убрать мою группу",
}
