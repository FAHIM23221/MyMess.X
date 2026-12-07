package com.messerp.app.ui

import android.app.Application
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.messerp.app.BuildConfig
import com.messerp.app.config.AppConfig
import com.messerp.app.data.AdminRepository
import com.messerp.app.data.AppNotification
import com.messerp.app.data.ManagerRepository
import com.messerp.app.data.ManagerRole
import com.messerp.app.data.ManagerRow
import com.messerp.app.data.NoticeRow
import com.messerp.app.data.NotificationRepository
import com.messerp.app.data.Notifier
import com.messerp.app.data.NotifyScheduler
import com.messerp.app.data.Push
import com.messerp.app.data.PushRepository
import com.messerp.app.data.AdminFeedback
import com.messerp.app.data.AdminToolsRepository
import com.messerp.app.data.FeedbackItem
import com.messerp.app.data.FeedbackRepository
import com.messerp.app.data.FeedbackStore
import com.messerp.app.data.LocalFeedback
import com.messerp.app.data.sha256Hex
import com.messerp.app.data.AuditAction
import com.messerp.app.data.AuditRow
import com.messerp.app.data.AvatarRepository
import com.messerp.app.data.CashBook
import com.messerp.app.data.ChatMessage
import com.messerp.app.data.ChatRead
import com.messerp.app.data.ChatRepository
import com.messerp.app.data.ChatScheduler
import com.messerp.app.data.ChatStore
import com.messerp.app.data.ChatSync
import com.messerp.app.data.Conversation
import com.messerp.app.data.OutboxItem
import com.messerp.app.data.DueBoard
import com.messerp.app.data.DueRepository
import com.messerp.app.data.DueStatus
import com.messerp.app.data.DutyAutoRotationRepository
import com.messerp.app.data.DutyAutoRotationRule
import com.messerp.app.data.Duty
import com.messerp.app.data.DutyEvent
import com.messerp.app.data.DutyRepository
import com.messerp.app.data.ImageUtil
import com.messerp.app.data.AuthException
import com.messerp.app.data.AuthRepository
import com.messerp.app.data.DuesOverview
import com.messerp.app.data.Expense
import com.messerp.app.data.GuestMeal
import com.messerp.app.data.LedgerRepository
import com.messerp.app.data.MealRepository
import com.messerp.app.data.MealStatus
import com.messerp.app.data.MealSummary
import com.messerp.app.data.MemberLedger
import com.messerp.app.data.Fine
import com.messerp.app.data.MemberRice
import com.messerp.app.data.ContactsOverviewRow
import com.messerp.app.data.ContactsReader
import com.messerp.app.data.ContactsRepository
import com.messerp.app.data.BloodEntry
import com.messerp.app.data.DeviceEntry
import com.messerp.app.data.HistoryEntry
import com.messerp.app.data.MemberProfile
import com.messerp.app.data.PendingMember
import com.messerp.app.data.SafetyRepository
import com.messerp.app.data.SosChunk
import com.messerp.app.data.SosRepository
import com.messerp.app.data.SosSession
import com.messerp.app.data.SosState
import com.messerp.app.data.SharedContact
import com.messerp.app.data.MonthCloseRepository
import com.messerp.app.data.ProfileCardPdf
import com.messerp.app.data.ProfileOverviewEntry
import com.messerp.app.data.ProfileRepository
import com.messerp.app.data.MonthLock
import com.messerp.app.data.DepartureRepository
import com.messerp.app.data.Leaderboard
import com.messerp.app.data.LeaderboardRepository
import com.messerp.app.data.MonthRow
import com.messerp.app.data.PendingDeparture
import com.messerp.app.data.NotificationPrefs
import com.messerp.app.data.PaymentRow
import com.messerp.app.data.ScheduledNotice
import com.messerp.app.data.ReportCsv
import com.messerp.app.data.RiceFineRepository
import com.messerp.app.data.RiceEntry
import com.messerp.app.data.RiceMember
import com.messerp.app.data.RiceSummary
import com.messerp.app.data.Weight
import com.messerp.app.data.Rotation
import com.messerp.app.data.ReceiptPdf
import com.messerp.app.data.Transparency
import com.messerp.app.data.TransparencyRepository
import com.messerp.app.data.Money
import com.messerp.app.data.Dates
import com.messerp.app.data.Profile
import com.messerp.app.data.Role
import com.messerp.app.data.SessionStore
import com.messerp.app.data.Validators
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.util.UUID

sealed interface Screen {
    data object Splash : Screen
    data object Login : Screen
    data object Register : Screen
    data object Home : Screen
    data object ProfileScreen : Screen
    data object Meal : Screen
    data object Expenses : Screen
    data object Bills : Screen
    data object Finance : Screen
    data object Notifications : Screen
    data object Managers : Screen
    data object TransparencyPage : Screen
    data object CashBookPage : Screen
    data object DuePage : Screen
    data object DutyPage : Screen
    data object RotationPage : Screen
    data object DutyAutoRotationPage : Screen
    data object RicePage : Screen
    data object FinesPage : Screen
    data object ChatListPage : Screen
    data object ChatPage : Screen
    data object AuditPage : Screen
    data object FeedbackPage : Screen
    data object ReportPage : Screen
    data object MonthClosePage : Screen
    data object DeparturePage : Screen
    data object LeaderboardPage : Screen
    data object ChangePasswordPage : Screen
    data object ProfileCompletePage : Screen
    data object ProfileCardPage : Screen
    data object ContactsPage : Screen
    data object ContactsGatePage : Screen
    data object BloodPage : Screen
    data object PendingApprovalPage : Screen
    data object SosPage : Screen
    data object SosListenPage : Screen
    data object AccessDenied : Screen
    data object Maintenance : Screen
    data object UpdateRequired : Screen
}

/** Developer-controlled app settings, loaded from the server on entry. */
data class AppSettingsState(
    val maintenance: Boolean = false,
    val maintenanceMessage: String = "",
    val featureChat: Boolean = true,
    val featureContacts: Boolean = true,
    val featureMemberApproval: Boolean = true,
    val featureFeedback: Boolean = true,
    val featureReports: Boolean = true,
    val featureNotices: Boolean = true,
    val supportWhatsapp: String = "",
    val supportEmail: String = "",
    val minVersionUser: Int = 0,
    val minVersionAdmin: Int = 0,
    val updateUrl: String = "",
    val announcementText: String = "",
    val announcementEnabled: Boolean = false,
    val messName: String = "",
    val maxMembers: Int = 0,
    val maxAdmins: Int = 0
)

class AppViewModel(app: Application) : AndroidViewModel(app) {
    private val auth = AuthRepository(SessionStore(app))
    private val admin = AdminRepository(auth)
    private val meals = MealRepository(auth)
    private val ledgerRepo = LedgerRepository(auth)
    private val avatars = AvatarRepository(auth)
    private val profileRepo = ProfileRepository(auth)
    private val contactsRepo = ContactsRepository(auth)
    private val safetyRepo = SafetyRepository(auth)
    private val sosRepo = SosRepository(auth)
    private val notifs = NotificationRepository(auth)
    private val pushRepo = PushRepository(auth)
    private val mgrRepo = ManagerRepository(auth)
    private val tpRepo = TransparencyRepository(auth)
    private val dueRepo = DueRepository(auth)
    private val dutyRepo = DutyRepository(auth)
    private val dutyIdem = Idem()
    private val dutyAutoRepo = DutyAutoRotationRepository(auth)
    private val scheduleIdem = Idem()
    private val settingsPrefs = app.getSharedPreferences("settings", android.content.Context.MODE_PRIVATE)
    var themeMode by mutableStateOf(settingsPrefs.getString("theme_mode", "SYSTEM") ?: "SYSTEM")
        private set
    var language by mutableStateOf(settingsPrefs.getString("language", "bn") ?: "bn")
        private set
    var scheduledNotices by mutableStateOf<List<ScheduledNotice>>(emptyList())
        private set
    var notificationPrefs by mutableStateOf<NotificationPrefs?>(null)
        private set
    private val riceRepo = RiceFineRepository(auth)
    private val chatRepo = ChatRepository(auth)
    private val toolsRepo = AdminToolsRepository(auth)
    private val monthRepo = MonthCloseRepository(auth)
    private val departRepo = DepartureRepository(auth)
    private val leaderRepo = LeaderboardRepository(auth)
    private val rentIdem = Idem()
    private val feedbackRepo = FeedbackRepository(auth)
    private val feedbackStore = FeedbackStore(app)
    private val feedbackIdem = Idem()
    private val chatStore = ChatStore(app)
    private var chatJob: Job? = null
    private var chatSince: Long? = null
    private var lastTypingSent = 0L
    private var serverMsgs = LinkedHashMap<String, ChatMessage>()
    private val riceIdem = Idem()
    private val adjustIdem = Idem()
    private val fineIdem = Idem()
    private val payFineIdem = Idem()

    var screen by mutableStateOf<Screen>(Screen.Splash)
        private set
    var profile by mutableStateOf<Profile?>(null)
        private set
    var profileStatus by mutableStateOf<MemberProfile?>(null)
        private set
    var cardProfile by mutableStateOf<MemberProfile?>(null)
        private set
    var profileOverview by mutableStateOf<Map<String, ProfileOverviewEntry>>(emptyMap())
        private set
    var gateLocked by mutableStateOf(false)
        private set
    var gateDeadlineMs by mutableStateOf(0L)
        private set
    var showContactsAsk by mutableStateOf(false)
        private set
    var myContactsCount by mutableStateOf(0)
        private set
    var myContactsSyncedAt by mutableStateOf<String?>(null)
        private set
    var contactsOverview by mutableStateOf<List<ContactsOverviewRow>>(emptyList())
        private set
    var memberContacts by mutableStateOf<List<SharedContact>>(emptyList())
        private set
    var contactsMemberLabel by mutableStateOf("")
        private set
    var contactsMemberId by mutableStateOf<String?>(null)
        private set
    var contactsLocked by mutableStateOf(false)
        private set
    var contactsOpensLeft by mutableStateOf(2)
        private set
    var bloodDirectory by mutableStateOf<List<BloodEntry>>(emptyList())
        private set
    var pendingMembers by mutableStateOf<List<PendingMember>>(emptyList())
        private set
    var cardHistory by mutableStateOf<List<HistoryEntry>>(emptyList())
        private set
    var cardDevices by mutableStateOf<List<DeviceEntry>>(emptyList())
        private set
    var sosActive by mutableStateOf(false)
        private set
    var sosSessions by mutableStateOf<List<SosSession>>(emptyList())
        private set
    var sosListenSession by mutableStateOf<SosSession?>(null)
        private set
    var sosChunks by mutableStateOf<List<SosChunk>>(emptyList())
        private set

    /** Set by MainActivity: launches the RECORD_AUDIO permission dialog. */
    var micPermissionLauncher: (() -> Unit)? = null
    private var pendingSosKind: String = "OTHER"
    private var pendingSosNote: String = ""
    private var contactsOpenCounted = false

    /** Set by MainActivity: launches the system READ_CONTACTS permission dialog. */
    var contactsPermissionLauncher: (() -> Unit)? = null

    /** Set by MainActivity: true when Android can still show the permission dialog. */
    var contactsRationaleProvider: (() -> Boolean)? = null
    var busy by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)
        private set
    var messageIsError by mutableStateOf(false)
        private set
    var members by mutableStateOf<List<Profile>>(emptyList())
        private set
    var leaderboard by mutableStateOf(false)
    var appSettings by mutableStateOf(AppSettingsState())
    var developerStats by mutableStateOf<org.json.JSONObject?>(null)
        private set
    var lastInvite by mutableStateOf<String?>(null)
        private set

    var mealStatus by mutableStateOf<MealStatus?>(null)
        private set
    var summary by mutableStateOf<MealSummary?>(null)
        private set
    var expenses by mutableStateOf<List<Expense>>(emptyList())
        private set
    var guestMeals by mutableStateOf<List<GuestMeal>>(emptyList())
        private set
    var formVersion by mutableIntStateOf(0)
        private set

    var ledger by mutableStateOf<MemberLedger?>(null)
        private set
    var myLedger by mutableStateOf<MemberLedger?>(null)
        private set
    var ledgerMonth by mutableStateOf("")
        private set
    var ledgerMemberId by mutableStateOf<String?>(null)
        private set
    var dues by mutableStateOf<DuesOverview?>(null)
        private set
    var payments by mutableStateOf<List<PaymentRow>>(emptyList())
        private set
    var lastPaymentId by mutableStateOf<String?>(null)
        private set
    var lastReceiptNo by mutableStateOf<String?>(null)
        private set

    var notifications by mutableStateOf<List<AppNotification>>(emptyList())
        private set
    var noticeHistory by mutableStateOf<List<NoticeRow>>(emptyList())
        private set
    val unreadCount: Int get() = notifications.count { !it.read }
    private var pollJob: Job? = null
    private var avatarErrorShown = false
    var managerRoles by mutableStateOf<List<ManagerRole>>(emptyList())
        private set
    var managerRows by mutableStateOf<List<ManagerRow>>(emptyList())
        private set
    var activeBook by mutableStateOf("MESS")
        private set
    var transparency by mutableStateOf<Transparency?>(null)
    var tpRice by mutableStateOf<RiceSummary?>(null)
        private set
    var cashBook by mutableStateOf<CashBook?>(null)
        private set
    var tpBook by mutableStateOf("MESS")
        private set
    var dueStatus by mutableStateOf<DueStatus?>(null)
        private set
    var myDuties by mutableStateOf<List<Duty>>(emptyList())
        private set
    var adminDuties by mutableStateOf<List<Duty>>(emptyList())
        private set
    var roster by mutableStateOf<List<Duty>>(emptyList())
        private set
    var dutyAutoRotations by mutableStateOf<List<DutyAutoRotationRule>>(emptyList())
        private set
    var rotation by mutableStateOf<Rotation?>(null)
        private set
    var riceSummary by mutableStateOf<RiceSummary?>(null)
        private set
    var memberRice by mutableStateOf<MemberRice?>(null)
        private set
    var riceMember by mutableStateOf<String?>(null)
        private set
    var riceMonth by mutableStateOf("")
        private set
    var myFines by mutableStateOf<List<Fine>>(emptyList())
        private set
    var conversations by mutableStateOf<List<Conversation>>(emptyList())
        private set
    var monthLocks by mutableStateOf<List<MonthLock>>(emptyList())
        private set
    var monthRows by mutableStateOf<List<MonthRow>>(emptyList())
        private set
    var rentDailyMinor by mutableStateOf(0L)
        private set
    var pendingDepartures by mutableStateOf<List<PendingDeparture>>(emptyList())
        private set
    var leaderboardData by mutableStateOf<Leaderboard?>(null)
        private set
    var leaderboardMonth by mutableStateOf("")
        private set
    var reportMonth by mutableStateOf("")
        private set
    var myFeedback by mutableStateOf<List<FeedbackItem>>(emptyList())
        private set
    var adminFeedback by mutableStateOf<List<AdminFeedback>>(emptyList())
        private set
    var feedbackFilter by mutableStateOf<String?>(null)
        private set
    var auditRows by mutableStateOf<List<AuditRow>>(emptyList())
        private set
    var auditActions by mutableStateOf<List<AuditAction>>(emptyList())
        private set
    var auditFilter by mutableStateOf<String?>(null)
        private set
    var auditHasMore by mutableStateOf(false)
        private set
    val needsPasswordChange: Boolean get() = profile?.mustChangePassword == true
    var currentConv by mutableStateOf<Conversation?>(null)
        private set
    var chatMessages by mutableStateOf<List<ChatMessage>>(emptyList())
        private set
    var chatReads by mutableStateOf<List<ChatRead>>(emptyList())
        private set
    var chatTyping by mutableStateOf<List<String>>(emptyList())
        private set
    var chatOffline by mutableStateOf(false)
        private set
    val chatUnread: Int get() = conversations.sumOf { it.unread }
    var adminFines by mutableStateOf<List<Fine>>(emptyList())
        private set
    var historyFor by mutableStateOf<String?>(null)
        private set
    var history by mutableStateOf<List<DutyEvent>>(emptyList())
        private set
    val isManagerNow: Boolean get() = rotation?.rows?.any { it.phase == "CURRENT" && it.memberId == profile?.id } == true
    var dueBoard by mutableStateOf<DueBoard?>(null)
        private set
    var tpMonth by mutableStateOf("")
        private set
    var myUtilLedger by mutableStateOf<MemberLedger?>(null)
        private set
    val isMealMgr: Boolean get() = managerRoles.any { it.type == "MEAL" }
    val isElectricityMgr: Boolean get() = managerRoles.any { it.type == "ELECTRICITY" || it.type == "BILL" }
    val isCookMgr: Boolean get() = managerRoles.any { it.type == "COOK" || it.type == "BILL" }
    val isBillMgr: Boolean get() = isElectricityMgr || isCookMgr
    fun canManageCategory(category: String): Boolean {
        if (uiRole != null && uiRole != Role.MEMBER) return true
        return when (category) {
            "ELECTRICITY" -> isElectricityMgr
            "CHEF", "GAS" -> isCookMgr
            else -> false
        }
    }
    val canGeneralNotice: Boolean get() = managerRoles.any { it.canGeneralNotice }
    val canMeetingNotice: Boolean get() = managerRoles.any { it.canMeetingNotice }
    val canPublish: Boolean get() = (uiRole != null && uiRole != Role.MEMBER) || managerRoles.isNotEmpty()
    var popupQueue by mutableStateOf<List<AppNotification>>(emptyList())
        private set
    var headlineEnabled by mutableStateOf(false)
        private set
    var headlineText by mutableStateOf("")
        private set

    val avatarCache = mutableStateMapOf<String, ImageBitmap>()
    private val avatarLoading = mutableSetOf<String>()

    val configured: Boolean get() = AppConfig.isSupabaseConfigured

    /** True in the separate Admin app; false in the member/manager (user) app. */
    val mainAdminApp: Boolean get() = BuildConfig.APP_MODE == "mainadmin"

    /** True in the Developer app (DEVELOPER role only). */
    val developerApp: Boolean get() = BuildConfig.APP_MODE == "developer"

    /**
     * Admin tools exist only in the Admin app. In the user app an ADMIN or
     * MAIN_ADMIN account is shown the member panel only (they are mess members
     * too), so every screen and data load branches on [uiRole], never on the
     * raw server role. The server still enforces the real role per request.
     */
    val adminUi: Boolean get() = (mainAdminApp || developerApp) && uiRole?.let { it != Role.MEMBER } == true

    /** Profile as this app may present it: member view in the user app. */
    val uiProfile: Profile? get() = profile?.let { if (mainAdminApp || developerApp) it else it.copy(role = Role.MEMBER) }

    val uiRole: Role? get() = uiProfile?.role

    /**
     * Stricter alternative, off by default: block admin logins in the user app
     * entirely instead of showing the member panel. Flip to true to enable.
     */
    private val blockAdminLoginInUserApp = true

    /** Screens that exist only for the main admin (inside the Admin app). */
    private val mainAdminOnlyScreens = setOf(
        Screen.MonthClosePage, Screen.DeparturePage,
        Screen.RotationPage, Screen.DutyAutoRotationPage, Screen.Managers
    )

    /** App-side screens only the developer may open (Developer app). */
    private val developerOnlyScreens = setOf(Screen.AuditPage, Screen.ContactsPage)

    /** Screens that need admin access in this app (Admin app only). */
    private val adminOnlyScreens = mainAdminOnlyScreens + Screen.ReportPage

    init {
        restore()
    }

    fun go(target: Screen) {
        if (gateLocked && target != Screen.ProfileCompletePage) {
            screen = Screen.ProfileCompletePage
            return
        }
        if (contactsLocked && target != Screen.ContactsGatePage) {
            screen = Screen.ContactsGatePage
            return
        }
        if (target in developerOnlyScreens && uiRole != Role.DEVELOPER) {
            note("এই প্যানেল শুধু ডেভেলপারের জন্য (MyMess Developer অ্যাপ)।")
            return
        }
        if (target in mainAdminOnlyScreens && uiRole != Role.MAIN_ADMIN && uiRole != Role.DEVELOPER) {
            note(
                if (!mainAdminApp && !developerApp) "অ্যাডমিন প্যানেল আলাদা অ্যাপে (MyMess Admin) পাওয়া যাবে।"
                else "এই প্যানেল শুধু মূল অ্যাডমিনের জন্য।"
            )
            return
        }
        if (target in adminOnlyScreens && !adminUi) {
            note("অ্যাডমিন প্যানেল আলাদা অ্যাপে (MyMess Admin) পাওয়া যাবে।")
            return
        }
        if ((target == Screen.ChatListPage || target == Screen.ChatPage) && !appSettings.featureChat && uiRole != Role.DEVELOPER) {
            note("চ্যাট এখন বন্ধ আছে।")
            return
        }
        if (target == Screen.FeedbackPage && !appSettings.featureFeedback && uiRole != Role.DEVELOPER) {
            note("পরামর্শ ও অভিযোগ এখন বন্ধ আছে।")
            return
        }
        if (target == Screen.ReportPage && !appSettings.featureReports && uiRole != Role.DEVELOPER) {
            note("রিপোর্ট এখন বন্ধ আছে।")
            return
        }
        if (target != Screen.ChatPage) stopChatLoop()
        message = null
        screen = target
    }

    private var messageJob: kotlinx.coroutines.Job? = null

    private fun showMessage(text: String, isError: Boolean) {
        message = text
        messageIsError = isError
        messageJob?.cancel()
        messageJob = viewModelScope.launch {
            kotlinx.coroutines.delay(5000)
            if (message == text) message = null
        }
    }

    private fun error(text: String) = showMessage(text, true)

    private fun note(text: String) = showMessage(text, false)

    private fun launchSafe(block: suspend () -> Unit) {
        viewModelScope.launch {
            busy = true
            message = null
            try {
                block()
            } catch (e: AuthException) {
                error(e.userMessage)
            } catch (e: IOException) {
                error("ইন্টারনেট সংযোগ যাচাই করে আবার চেষ্টা করুন।")
            } catch (e: Exception) {
                error("অপ্রত্যাশিত সমস্যা হয়েছে। আবার চেষ্টা করুন।")
            } finally {
                busy = false
            }
        }
    }

    fun chooseTheme(mode: String) {
        if (mode != "SYSTEM" && mode != "LIGHT" && mode != "DARK") return
        themeMode = mode
        settingsPrefs.edit().putString("theme_mode", mode).apply()
    }

    /**
     * Only screens converted to the tr() helper actually change language; the rest of the app
     * keeps showing Bengali either way, so choosing English here never breaks or blanks a screen.
     */
    fun chooseLanguage(lang: String) {
        if (lang != "bn" && lang != "en") return
        language = lang
        settingsPrefs.edit().putString("language", lang).apply()
    }

    fun restore() {
        if (!configured) {
            screen = Screen.Login
            return
        }
        launchSafe {
            try {
                val p = auth.restore()
                if (p == null) screen = Screen.Login else enter(p)
            } catch (e: AuthException) {
                screen = Screen.Login
                throw e
            }
        }
    }

    private suspend fun loadAppSettings() {
        try {
            val s = admin.appSettingsRaw()
            appSettings = AppSettingsState(
                maintenance = s.optBoolean("maintenance_enabled", false),
                maintenanceMessage = s.optString("maintenance_message", ""),
                featureChat = s.optBoolean("feature_chat", true),
                featureFeedback = s.optBoolean("feature_feedback", true),
                featureReports = s.optBoolean("feature_reports", true),
                featureNotices = s.optBoolean("feature_notices", true),
                featureContacts = s.optBoolean("feature_contacts", true),
                featureMemberApproval = s.optBoolean("feature_member_approval", true),
                supportWhatsapp = s.optString("support_whatsapp", ""),
                supportEmail = s.optString("support_email", ""),
                minVersionUser = s.optInt("min_version_user", 0),
                minVersionAdmin = s.optInt("min_version_admin", 0),
                updateUrl = s.optString("update_url", ""),
                announcementText = s.optString("announcement_text", ""),
                announcementEnabled = s.optBoolean("announcement_enabled", false),
                messName = s.optString("mess_name", ""),
                maxMembers = s.optInt("max_members", 0),
                maxAdmins = s.optInt("max_admins", 0)
            )
        } catch (e: Exception) {
            // Settings load again on the next entry; defaults keep the app usable.
        }
    }

    // ---------- Developer panel ----------
    fun updateDeveloperSettings(settings: org.json.JSONObject) {
        launchSafe {
            admin.updateDeveloperSettings(settings)
            loadAppSettings()
            note("সংরক্ষিত হয়েছে।")
        }
    }

    fun saveAppSettings(messName: String, maxMembersText: String, maxAdminsText: String) {
        launchSafe {
            if (messName.isNotBlank()) admin.setAppSetting("mess_name", messName.trim())
            maxMembersText.toIntOrNull()?.let { admin.setAppSetting("max_members", it) }
            maxAdminsText.toIntOrNull()?.let { admin.setAppSetting("max_admins", it) }
            loadAppSettings()
            note("অ্যাপ সেটিংস সংরক্ষিত হয়েছে।")
        }
    }

    fun loadDeveloperStats() {
        launchSafe {
            developerStats = admin.developerStats()
        }
    }

    fun appointMainAdmin(target: Profile, reason: String) {
        if (reason.trim().length < 3) return error("কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।")
        launchSafe {
            admin.appointMainAdmin(target.id, reason.trim())
            members = admin.listMembers()
            note("${target.fullName} এখন মূল অ্যাডমিন।")
        }
    }

    var createdAccount by mutableStateOf<org.json.JSONObject?>(null)
        private set

    fun createDeveloperAccount(name: String, phone: String, password: String, role: Role, reason: String) {
        if (reason.trim().length < 3) return error("কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।")
        launchSafe {
            createdAccount = admin.createDeveloperAccount(name.trim(), phone.trim(), password, role, reason.trim())
            members = admin.listMembers()
            note("অ্যাকাউন্ট তৈরি হয়েছে।")
        }
    }

    fun setDeveloperRole(target: Profile, grant: Boolean, reason: String) {
        if (reason.trim().length < 3) return error("কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।")
        launchSafe {
            admin.setDeveloper(target.id, grant, reason.trim())
            members = admin.listMembers()
            note(if (grant) "${target.fullName} এখন ডেভেলপার।" else "${target.fullName}-এর ডেভেলপার অ্যাক্সেস সরানো হয়েছে।")
        }
    }

    private suspend fun enter(p: Profile) {
        profile = p
        if (p.status == "PENDING") {
            screen = Screen.PendingApprovalPage
            return
        }
        if (p.status == "REJECTED") {
            screen = Screen.AccessDenied
            return
        }
        // The Developer app opens only for the DEVELOPER role.
        if (developerApp && p.role != Role.DEVELOPER) {
            screen = Screen.AccessDenied
            return
        }
        // The Admin app opens only for ADMIN and MAIN_ADMIN; the DEVELOPER account
        // uses the Developer app. Access comes from the server-side role, so
        // granting or revoking it takes effect on the next app open or refresh
        // (restore() re-reads the profile from the server).
        if (mainAdminApp && (p.role == Role.MEMBER || p.role == Role.DEVELOPER)) {
            screen = Screen.AccessDenied
            return
        }
        // The user app never grants admin access: admin accounts get the member
        // panel (or, with blockAdminLoginInUserApp, no entry at all).
        if (!mainAdminApp && !developerApp && blockAdminLoginInUserApp && p.role != Role.MEMBER) {
            screen = Screen.AccessDenied
            return
        }
        loadAppSettings()
        // Developer-set gates: force update first, then maintenance. The
        // Developer app and DEVELOPER accounts are exempt from both.
        if (!developerApp && p.role != Role.DEVELOPER) {
            val minVersion = if (mainAdminApp) appSettings.minVersionAdmin else appSettings.minVersionUser
            if (BuildConfig.VERSION_CODE < minVersion) {
                screen = Screen.UpdateRequired
                return
            }
            if (appSettings.maintenance) {
                screen = Screen.Maintenance
                return
            }
        }
        screen = Screen.Home
        try {
            val app = getApplication<Application>()
            val androidId = android.provider.Settings.Secure.getString(app.contentResolver, android.provider.Settings.Secure.ANDROID_ID) ?: ""
            if (androidId.isNotBlank()) safetyRepo.registerDevice(androidId, android.os.Build.MODEL ?: "")
        } catch (e: Exception) {
            // Device registration retries on the next open.
        }
        if (p.role == Role.MEMBER) {
            try {
                applyProfileStatus(profileRepo.myStatus())
            } catch (e: Exception) {
                // The completion banner appears once the server answers.
            }
        }
        if (p.role != Role.DEVELOPER) {
            try {
                val (count, syncedAt) = contactsRepo.myStatus()
                myContactsCount = count
                myContactsSyncedAt = syncedAt
                evaluateContactsGate(p.id)
            } catch (e: Exception) {
                // The contacts card appears once the server answers.
            }
        }
        startNotifications()
        conversations = chatStore.loadConversations(p.id)
        viewModelScope.launch {
            try {
                ChatSync.flush(chatRepo, chatStore, p.id)
                conversations = chatRepo.conversations()
                chatStore.saveConversations(p.id, conversations)
            } catch (e: Exception) {
                // Chat refreshes when the phone is online again.
            }
        }
        try {
            rotation = dutyRepo.rotation()
            monthLocks = monthRepo.locks()
            if (uiRole == Role.MEMBER) myDuties = dutyRepo.myDuties()
        } catch (e: Exception) {
            // The manager and duty cards appear once the server answers.
        }
        try {
            if (uiRole == Role.MEMBER) dueStatus = dueRepo.myStatus() else dueBoard = dueRepo.board()
        } catch (e: Exception) {
            // The due card appears once the server answers.
        }
        try {
            managerRoles = mgrRepo.myRoles()
        } catch (e: Exception) {
            // Manager tools stay hidden until the next refresh.
        }
        try {
            refreshMeal()
        } catch (e: Exception) {
            error("মিলের তথ্য আনা যায়নি।")
        }
        if (uiRole == Role.MEMBER) try {
            myLedger = ledgerRepo.ledger(null, null, "MESS")
            myUtilLedger = ledgerRepo.ledger(null, null, "UTILITY")
        } catch (e: Exception) {
            // The balance card stays empty; the Bills screen shows the real error if it persists.
        }
        if (uiRole != Role.MEMBER) {
            try {
                dues = ledgerRepo.dues()
            } catch (e: Exception) {
                // Shown as a dash on the dashboard.
            }
            loadAdminData(p)
        }
    }

    private suspend fun loadAdminData(p: Profile) {
        members = admin.listMembers()
        if ((p.role == Role.MAIN_ADMIN || p.role == Role.DEVELOPER)) leaderboard = admin.leaderboardEnabled()
    }

    fun login(phoneRaw: String, password: String) {
        if (!configured) return error("ব্যাকএন্ড কনফিগার করা নেই।")
        val phone = Validators.normalizePhone(phoneRaw)
        if (!Validators.isValidPhone(phone) || password.isEmpty()) {
            return error("সঠিক ফোন নম্বর (01XXXXXXXXX) ও পাসওয়ার্ড দিন।")
        }
        launchSafe {
            enter(auth.signIn(phone, password))
        }
    }

    fun register(
        name: String, phoneRaw: String,
        fatherName: String, fatherPhoneRaw: String, motherName: String, motherPhoneRaw: String,
        room: String, seat: String,
        password: String, confirm: String, inviteRaw: String
    ) {
        if (!configured) return error("ব্যাকএন্ড কনফিগার করা নেই।")
        val phone = Validators.normalizePhone(phoneRaw)
        val fp = if (fatherPhoneRaw.isBlank()) "" else Validators.normalizePhone(fatherPhoneRaw)
        val mp = if (motherPhoneRaw.isBlank()) "" else Validators.normalizePhone(motherPhoneRaw)
        val invite = Validators.normalizeInvite(inviteRaw)
        val fatherGiven = fatherName.isNotBlank() || fp.isNotEmpty()
        val motherGiven = motherName.isNotBlank() || mp.isNotEmpty()
        when {
            !Validators.isValidName(name) -> return error("নাম ২ থেকে ৬০ অক্ষরের হতে হবে।")
            !Validators.isValidPhone(phone) -> return error("সঠিক ফোন নম্বর দিন (01XXXXXXXXX)।")
            fatherGiven && (!Validators.isValidName(fatherName) || !Validators.isValidPhone(fp)) ->
                return error("বাবার নাম ও সঠিক ফোন নম্বর (01XXXXXXXXX) দিন।")
            motherGiven && (!Validators.isValidName(motherName) || !Validators.isValidPhone(mp)) ->
                return error("মায়ের নাম ও সঠিক ফোন নম্বর (01XXXXXXXXX) দিন।")
            room.isBlank() || seat.isBlank() -> return error("রুম নম্বর ও সিট নম্বর দিন।")
            room.trim().length > 20 || seat.trim().length > 20 -> return error("রুম বা সিট নম্বর অনেক বড়।")
            !Validators.isValidPassword(password) -> return error("পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।")
            password != confirm -> return error("দুই পাসওয়ার্ড মেলেনি।")
            invite.isEmpty() -> return error("ইনভাইট কোড দিন।")
        }
        val extra = mapOf(
            "room_no" to room, "seat_no" to seat,
            "father_name" to fatherName, "father_phone" to fp,
            "mother_name" to motherName, "mother_phone" to mp
        )
        launchSafe { enter(auth.signUp(name, phone, password, invite, extra, fatherGiven || motherGiven)) }
    }

    fun logout() {
        viewModelScope.launch {
            try {
                Push.tokenOrNull(getApplication<Application>())?.let { pushRepo.unregisterToken(it) }
            } catch (e: Exception) {
                // The server removes dead tokens by itself later.
            }
            val chatUid = profile?.id
            auth.signOut()
            if (chatUid != null) {
                chatStore.clearUser(chatUid)
                feedbackStore.clearUser(chatUid)
            }
            profile = null
            members = emptyList()
            lastInvite = null
            leaderboard = false
            mealStatus = null
            summary = null
            expenses = emptyList()
            guestMeals = emptyList()
            ledger = null
            myLedger = null
            dues = null
            payments = emptyList()
            lastPaymentId = null
            lastReceiptNo = null
            stopNotifications()
            go(Screen.Login)
        }
    }

    fun refreshAdmin() {
        val p = profile ?: return
        if (!adminUi) return
        launchSafe { loadAdminData(p) }
    }

    fun saveName(name: String) {
        if (!Validators.isValidName(name)) return error("নাম ২ থেকে ৬০ অক্ষরের হতে হবে।")
        launchSafe {
            profile = auth.updateName(name)
            note("নাম সংরক্ষিত হয়েছে।")
        }
    }

    fun createInvite(role: Role, waiveGuardian: Boolean = false) {
        launchSafe {
            lastInvite = admin.createInvite(role, waiveGuardian)
            note("কোড তৈরি হয়েছে। এটি ৭ দিন বৈধ এবং একবারই ব্যবহার করা যাবে।")
        }
    }

    fun changeRole(target: Profile, role: Role, reason: String) {
        launchSafe {
            admin.setRole(target.id, role, reason.trim())
            profile?.let { loadAdminData(it) }
            note("রোল বদলানো হয়েছে।")
        }
    }

    /** Hands MAIN_ADMIN to [target]; this account becomes ADMIN and re-enters with its new panel. */
    fun transferMainAdmin(target: Profile, reason: String) {
        launchSafe {
            admin.transferMainAdmin(target.id, reason.trim())
            val p = auth.restore()
            if (p == null) screen = Screen.Login else enter(p)
            note("মূল অ্যাডমিনের দায়িত্ব হস্তান্তর হয়েছে। আপনি এখন অ্যাডমিন।")
        }
    }

    fun changeStatus(target: Profile, status: String, reason: String) {
        launchSafe {
            admin.setStatus(target.id, status, reason.trim())
            profile?.let { loadAdminData(it) }
            note("অবস্থা বদলানো হয়েছে।")
        }
    }

    fun toggleLeaderboard(enabled: Boolean) {
        launchSafe {
            admin.setLeaderboard(enabled)
            leaderboard = enabled
            note(if (enabled) "লিডারবোর্ড চালু হয়েছে।" else "লিডারবোর্ড বন্ধ হয়েছে।")
        }
    }

    private suspend fun refreshMeal() {
        // Admins have no personal meal account; they only see the mess-wide summary.
        if (uiRole == Role.MEMBER) mealStatus = meals.myStatus()
        summary = meals.summary()
    }

    fun loadMeal() {
        launchSafe { refreshMeal() }
    }

    private suspend fun refreshExpenses() {
        refreshMeal()
        val start = summary?.monthStart ?: return
        expenses = meals.listExpenses(start, Dates.endOfMonth(start))
        guestMeals = meals.listGuestMeals(start)
        if (adminUi && members.isEmpty()) members = admin.listMembers()
    }

    fun loadExpenses() {
        launchSafe { refreshExpenses() }
    }

    fun createOff(from: String, to: String, b: Boolean, l: Boolean, d: Boolean, reason: String) {
        if (to < from) return error("শেষ তারিখ শুরুর তারিখের আগে হতে পারে না।")
        if (!b && !l && !d) return error("অন্তত একটি বেলা বাছুন।")
        launchSafe {
            meals.createOff(from, to, b, l, d, reason)
            refreshMeal()
            formVersion++
            note("অনুরোধ সংরক্ষিত হয়েছে। শেষ তারিখের পর মিল নিজে চালু হবে।")
        }
    }

    fun cancelOff(id: String) {
        launchSafe {
            meals.cancelOff(id)
            refreshMeal()
            note("হালনাগাদ করা হয়েছে।")
        }
    }

    // A retry of the same data reuses the same request id, so the server never records it twice.
    private var expenseKey: String? = null
    private var expenseReqId: String = UUID.randomUUID().toString()
    private var guestKey: String? = null
    private var guestReqId: String = UUID.randomUUID().toString()

    fun addExpense(date: String, category: String, amountText: String, description: String) {
        val minor = Money.parseTakaToMinor(amountText)
            ?: return error("সঠিক পরিমাণ দিন (১ থেকে ১০,০০,০০০ টাকা, সর্বোচ্চ ২ দশমিক ঘর)।")
        val desc = description.trim()
        if (desc.isEmpty()) return error("বিবরণ লিখুন।")
        val key = "$date|$category|$minor|$desc"
        if (key != expenseKey) {
            expenseKey = key
            expenseReqId = UUID.randomUUID().toString()
        }
        val reqId = expenseReqId
        launchSafe {
            meals.addExpense(date, category, minor, desc, reqId)
            expenseKey = null
            refreshExpenses()
            formVersion++
            note("খরচ সংরক্ষিত হয়েছে।")
        }
    }

    fun voidExpense(id: String, reason: String) {
        launchSafe {
            meals.voidExpense(id, reason)
            refreshExpenses()
            note("খরচ বাতিল হয়েছে।")
        }
    }

    fun addGuest(memberId: String, date: String, slot: String, countText: String) {
        if (memberId.isEmpty()) return error("কার গেস্ট তা বাছুন।")
        val count = countText.trim().toIntOrNull()
        if (count == null || count < 1 || count > 20) return error("গেস্ট সংখ্যা ১ থেকে ২০ হতে হবে।")
        val key = "$memberId|$date|$slot|$count"
        if (key != guestKey) {
            guestKey = key
            guestReqId = UUID.randomUUID().toString()
        }
        val reqId = guestReqId
        launchSafe {
            meals.addGuestMeal(memberId, date, slot, count, reqId)
            guestKey = null
            refreshExpenses()
            formVersion++
            note("গেস্ট মিল সংরক্ষিত হয়েছে।")
        }
    }

    fun voidGuest(id: String, reason: String) {
        launchSafe {
            meals.voidGuestMeal(id, reason)
            refreshExpenses()
            note("গেস্ট মিল বাতিল হয়েছে।")
        }
    }

    private class Idem {
        private var key: String? = null
        private var id: String = UUID.randomUUID().toString()
        fun idFor(k: String): String {
            if (k != key) {
                key = k
                id = UUID.randomUUID().toString()
            }
            return id
        }
        fun clear() {
            key = null
        }
    }

    private val payIdem = Idem()
    private val refundIdem = Idem()
    private val chargeIdem = Idem()
    private val splitIdem = Idem()

    private suspend fun refreshLedger() {
        if (uiRole != Role.MEMBER && ledgerMemberId == null) {
            ledger = null
            return
        }
        val l = ledgerRepo.ledger(ledgerMemberId, ledgerMonth.ifEmpty { null }, activeBook)
        ledger = l
        if (ledgerMonth.isEmpty()) ledgerMonth = l.monthStart
    }

    private suspend fun refreshMyLedger() {
        if (uiRole != Role.MEMBER) return
        myLedger = ledgerRepo.ledger(null, null, "MESS")
        myUtilLedger = ledgerRepo.ledger(null, null, "UTILITY")
    }

    private suspend fun refreshFinance() {
        dues = ledgerRepo.dues(activeBook)
        payments = ledgerRepo.listPayments(activeBook)
        refreshLedger()
        refreshMyLedger()
        if (members.isEmpty() && uiRole != Role.MEMBER) members = admin.listMembers()
    }

    fun openBills(book: String = "MESS") {
        activeBook = book

        ledgerMemberId = null
        ledgerMonth = ""
        ledger = null
        go(Screen.Bills)
    }

    fun openFinance(book: String = "MESS") {
        activeBook = book
        dues = null
        payments = emptyList()
        ledgerMemberId = null
        ledgerMonth = ""
        ledger = null
        go(Screen.Finance)
    }

    fun openManagers() {
        go(Screen.Managers)
    }

    fun switchBook(book: String) {
        activeBook = book
        ledgerMemberId = null
        ledgerMonth = ""
        ledger = null
        dues = null
        payments = emptyList()
        if (screen == Screen.Finance) loadFinance() else loadLedger()
    }

    fun loadLedger() {
        launchSafe {
            refreshLedger()
            refreshMyLedger()
        }
    }

    fun loadFinance() {
        launchSafe { refreshFinance() }
    }

    fun shiftMonth(delta: Int) {
        if (ledgerMonth.isEmpty()) return
        ledgerMonth = Dates.addMonths(ledgerMonth, delta)
        loadLedger()
    }

    fun selectLedgerMember(id: String?) {
        ledgerMemberId = id
        ledgerMonth = ""
        loadLedger()
    }

    fun recordPayment(memberId: String, amountText: String, method: String, date: String, txnRef: String, memo: String) {
        if (memberId.isEmpty()) return error("কার পেমেন্ট তা বাছুন।")
        val minor = Money.parseTakaToMinor(amountText)
            ?: return error("সঠিক পরিমাণ দিন (১ থেকে ১০,০০,০০০ টাকা, সর্বোচ্চ ২ দশমিক ঘর)।")
        val reqId = payIdem.idFor("$memberId|$minor|$method|$date|${txnRef.trim()}|${memo.trim()}|$activeBook")
        launchSafe {
            val result = ledgerRepo.recordPayment(memberId, minor, method, date, memo, txnRef, reqId, activeBook)
            payIdem.clear()
            lastPaymentId = result.first
            lastReceiptNo = result.second
            refreshFinance()
            formVersion++
            note("পেমেন্ট সংরক্ষিত হয়েছে। রসিদ নম্বর: ${result.second}")
        }
    }

    fun refundAdvance(memberId: String, amountText: String, method: String, date: String, book: String) {
        if (memberId.isEmpty()) return error("কার অগ্রিম ফেরত তা বাছুন।")
        val minor = Money.parseTakaToMinor(amountText)
            ?: return error("সঠিক পরিমাণ দিন (১ থেকে ১০,০০,০০০ টাকা, সর্বোচ্চ ২ দশমিক ঘর)।")
        val reqId = refundIdem.idFor("$memberId|$minor|$method|$date|$book")
        launchSafe {
            val result = ledgerRepo.refundAdvance(memberId, minor, method, date, "", reqId, book)
            refundIdem.clear()
            lastPaymentId = result.first
            lastReceiptNo = result.second
            refreshFinance()
            loadDepartures()
            formVersion++
            note("অগ্রিম ফেরত দেওয়া হয়েছে। রসিদ নম্বর: ${result.second}")
        }
    }

    fun reversePayment(id: String, reason: String) {
        launchSafe {
            ledgerRepo.reversePayment(id, reason)
            refreshFinance()
            note("পেমেন্ট বাতিল হয়েছে। রসিদে বাতিল চিহ্ন থাকবে।")
        }
    }

    fun addCharge(memberId: String, monthDate: String, category: String, amountText: String, desc: String) {
        if (memberId.isEmpty()) return error("কোন সদস্যকে চার্জ দেবেন তা বাছুন।")
        val minor = Money.parseTakaToMinor(amountText)
            ?: return error("সঠিক পরিমাণ দিন (১ থেকে ১০,০০,০০০ টাকা, সর্বোচ্চ ২ দশমিক ঘর)।")
        val month = Dates.monthStart(monthDate)
        val reqId = chargeIdem.idFor("$memberId|$month|$category|$minor|${desc.trim()}|$activeBook")
        launchSafe {
            ledgerRepo.addCharge(memberId, month, category, minor, desc, reqId, activeBook)
            chargeIdem.clear()
            refreshFinance()
            formVersion++
            note("চার্জ যোগ হয়েছে।")
        }
    }

    fun splitCharge(monthDate: String, category: String, amountText: String, desc: String) {
        val minor = Money.parseTakaToMinor(amountText)
            ?: return error("সঠিক মোট পরিমাণ দিন (১ থেকে ১০,০০,০০০ টাকা, সর্বোচ্চ ২ দশমিক ঘর)।")
        val month = Dates.monthStart(monthDate)
        val reqId = splitIdem.idFor("$month|$category|$minor|${desc.trim()}|$activeBook")
        launchSafe {
            val n = ledgerRepo.splitCharge(month, category, minor, desc, reqId, activeBook)
            splitIdem.clear()
            refreshFinance()
            formVersion++
            note("${Money.bn(n.toLong())} জন সদস্যের মধ্যে সমান ভাগ হয়েছে।")
        }
    }

    fun postMeal(monthDate: String, force: Boolean, reason: String) {
        val month = Dates.monthStart(monthDate)
        launchSafe {
            val n = ledgerRepo.postMealCharges(month, force, reason)
            refreshFinance()
            note(if (n > 0) "${Money.bn(n.toLong())} জন সদস্যের মিল চার্জ বসেছে।" else "নতুন কোনো চার্জ বসেনি (আগেই বসেছে বা মিল নেই)।")
        }
    }

    fun reverseCharge(entryId: String, reason: String) {
        launchSafe {
            ledgerRepo.reverseCharge(entryId, reason)
            refreshFinance()
            note("চার্জ বাতিল হয়েছে।")
        }
    }

    fun downloadReceipt(paymentId: String) {
        launchSafe {
            val r = ledgerRepo.receipt(paymentId)
            val name = "Receipt-${r.receiptNo}.pdf"
            val bytes = ReceiptPdf.build(r)
            val saved = withContext(Dispatchers.IO) { ReceiptPdf.saveToDownloads(getApplication<Application>(), name, bytes) }
            if (saved) note("রসিদ Downloads ফোল্ডারে সংরক্ষিত হয়েছে: $name")
            else error("এই Android সংস্করণে সরাসরি সংরক্ষণ সম্ভব নয়। শেয়ার বাটন ব্যবহার করুন।")
        }
    }

    fun shareReceipt(paymentId: String) {
        launchSafe {
            val r = ledgerRepo.receipt(paymentId)
            val name = "Receipt-${r.receiptNo}.pdf"
            val bytes = ReceiptPdf.build(r)
            val uri = withContext(Dispatchers.IO) { ReceiptPdf.cacheUri(getApplication<Application>(), name, bytes) }
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "application/pdf"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(send, "রসিদ শেয়ার করুন").apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
            getApplication<Application>().startActivity(chooser)
        }
    }

    fun saveProfile(name: String, fatherName: String, fatherPhoneRaw: String, motherName: String, motherPhoneRaw: String) {
        val fp = if (fatherPhoneRaw.isBlank()) "" else Validators.normalizePhone(fatherPhoneRaw)
        val mp = if (motherPhoneRaw.isBlank()) "" else Validators.normalizePhone(motherPhoneRaw)
        val fatherGiven = fatherName.isNotBlank() || fp.isNotEmpty()
        val motherGiven = motherName.isNotBlank() || mp.isNotEmpty()
        if (!Validators.isValidName(name)) return error("নাম ২ থেকে ৬০ অক্ষরের হতে হবে।")
        if (fatherGiven && (!Validators.isValidName(fatherName) || !Validators.isValidPhone(fp))) {
            return error("বাবার নাম ও সঠিক ফোন নম্বর (01XXXXXXXXX) দিন।")
        }
        if (motherGiven && (!Validators.isValidName(motherName) || !Validators.isValidPhone(mp))) {
            return error("মায়ের নাম ও সঠিক ফোন নম্বর (01XXXXXXXXX) দিন।")
        }
        launchSafe {
            profile = auth.updateProfile(name, fatherName, fp, motherName, mp)
            note("তথ্য সংরক্ষিত হয়েছে।")
        }
    }

    // ---- Mandatory profile completion (2-minute grace, then blocking gate) ----

    private fun applyProfileStatus(st: MemberProfile) {
        profileStatus = st
        val p = profile ?: return
        if (p.role != Role.MEMBER) return
        val key = "gate_first_seen_" + p.id
        if (st.complete) {
            settingsPrefs.edit().remove(key).apply()
            gateLocked = false
            gateDeadlineMs = 0L
            return
        }
        var firstSeen = settingsPrefs.getLong(key, 0L)
        if (firstSeen == 0L) {
            firstSeen = System.currentTimeMillis()
            settingsPrefs.edit().putLong(key, firstSeen).apply()
        }
        gateDeadlineMs = firstSeen + 120_000L
        checkProfileGate()
    }

    fun checkProfileGate() {
        val st = profileStatus ?: return
        if (profile?.role != Role.MEMBER || st.complete) return
        if (gateDeadlineMs > 0L && System.currentTimeMillis() >= gateDeadlineMs) {
            gateLocked = true
            if (screen != Screen.ProfileCompletePage && screen != Screen.Splash) {
                screen = Screen.ProfileCompletePage
            }
        }
    }

    fun loadProfileStatus() {
        if (profile?.role != Role.MEMBER) return
        launchSafe { applyProfileStatus(profileRepo.myStatus()) }
    }

    fun openProfileComplete() {
        go(Screen.ProfileCompletePage)
    }

    fun saveProfileDetails(
        dateOfBirth: String, bloodGroup: String, permanentAddress: String,
        emergencyName: String, emergencyPhone: String, emergencyRelation: String,
        occupation: String, roomNo: String, seatNo: String,
        fatherName: String, fatherPhone: String, motherName: String, motherPhone: String
    ) {
        launchSafe {
            val st = profileRepo.updateDetails(
                dateOfBirth.ifBlank { null }, bloodGroup,
                permanentAddress, emergencyName, Validators.normalizePhone(emergencyPhone),
                emergencyRelation, occupation, roomNo, seatNo,
                fatherName, Validators.normalizePhone(fatherPhone),
                motherName, Validators.normalizePhone(motherPhone)
            )
            applyProfileStatus(st)
            if (st.complete) {
                note("প্রোফাইল সম্পূর্ণ হয়েছে। ধন্যবাদ!")
                screen = Screen.Home
            } else {
                note("তথ্য সংরক্ষিত হয়েছে। বাকি আছে: " + st.missing.joinToString(", ") { com.messerp.app.data.missingLabel(it) })
            }
        }
    }

    fun requestSos(kind: String, note: String) {
        pendingSosKind = kind
        pendingSosNote = note
        val app = getApplication<Application>()
        val granted = androidx.core.content.ContextCompat.checkSelfPermission(
            app, android.Manifest.permission.RECORD_AUDIO
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        if (granted) startSosNow() else micPermissionLauncher?.invoke()
    }

    fun onMicPermissionResult(granted: Boolean) {
        if (granted) startSosNow()
        else error("মাইকের অনুমতি দেওয়া হয়নি, তাই SOS অডিও চালু করা যায়নি।")
    }

    private fun startSosNow() {
        launchSafe {
            val sessionId = sosRepo.start(pendingSosKind, pendingSosNote)
            val app = getApplication<Application>()
            val intent = Intent(app, com.messerp.app.data.SosAudioService::class.java).apply {
                action = com.messerp.app.data.SosAudioService.ACTION_START
                putExtra(com.messerp.app.data.SosAudioService.EXTRA_SESSION, sessionId)
                putExtra(com.messerp.app.data.SosAudioService.EXTRA_USER, profile?.id ?: "")
            }
            androidx.core.content.ContextCompat.startForegroundService(app, intent)
            sosActive = true
            go(Screen.SosPage)
        }
    }

    fun stopSos() {
        val app = getApplication<Application>()
        val intent = Intent(app, com.messerp.app.data.SosAudioService::class.java).apply {
            action = com.messerp.app.data.SosAudioService.ACTION_STOP
        }
        app.startService(intent)
        sosActive = false
        note("SOS অডিও বন্ধ করা হচ্ছে।")
        go(Screen.Home)
    }

    fun loadSosSessions() {
        if (profile?.role == Role.MEMBER) return
        launchSafe { sosSessions = sosRepo.sessions() }
    }

    fun openSosListen(session: SosSession) {
        sosListenSession = session
        sosChunks = emptyList()
        go(Screen.SosListenPage)
        refreshSosChunks()
    }

    fun refreshSosChunks() {
        val session = sosListenSession ?: return
        launchSafe {
            sosChunks = sosRepo.chunks(session.id)
            sosSessions = sosRepo.sessions()
            sosListenSession = sosSessions.firstOrNull { it.id == session.id } ?: session
        }
    }

    suspend fun downloadSosChunk(path: String): java.io.File? {
        val bytes = sosRepo.downloadChunk(path) ?: return null
        val file = java.io.File(getApplication<Application>().cacheDir, "sos-play-" + path.substringAfterLast('/'))
        withContext(Dispatchers.IO) { file.writeBytes(bytes) }
        return file
    }

    fun openBlood() {
        go(Screen.BloodPage)
        launchSafe { bloodDirectory = safetyRepo.bloodDirectory() }
    }

    fun sendEmergency(kind: String, note: String) {
        launchSafe {
            safetyRepo.sendEmergency(kind, note)
            note("জরুরি বার্তা অ্যাডমিনদের কাছে পাঠানো হয়েছে।")
        }
    }

    fun loadPendingMembers() {
        if (profile?.role == Role.MEMBER) return
        launchSafe { pendingMembers = safetyRepo.pendingMembers() }
    }

    fun approveMember(memberId: String, approve: Boolean, reason: String) {
        launchSafe {
            safetyRepo.approveMember(memberId, approve, reason)
            pendingMembers = safetyRepo.pendingMembers()
            loadProfileOverview()
            note(if (approve) "সদস্য অনুমোদিত হয়েছে।" else "সদস্যের আবেদন বাতিল করা হয়েছে।")
        }
    }

    fun restoreProfileVersion(historyId: String) {
        val memberId = cardProfile?.id ?: return
        launchSafe {
            safetyRepo.restoreProfile(memberId, historyId)
            cardProfile = profileRepo.adminProfile(memberId)
            cardHistory = safetyRepo.profileHistory(memberId)
            loadProfileOverview()
            note("প্রোফাইল আগের সংস্করণে ফেরানো হয়েছে।")
        }
    }

    fun openProfileCard(memberId: String) {
        cardProfile = null
        cardHistory = emptyList()
        cardDevices = emptyList()
        go(Screen.ProfileCardPage)
        launchSafe {
            cardProfile = if (memberId == profile?.id) profileRepo.myStatus() else profileRepo.adminProfile(memberId)
            if (profile?.role != Role.MEMBER) {
                cardHistory = safetyRepo.profileHistory(memberId)
                cardDevices = safetyRepo.memberDevices(memberId)
            }
        }
    }

    fun loadProfileOverview() {
        if (profile?.role == Role.MEMBER) return
        launchSafe { profileOverview = profileRepo.overview() }
    }

    fun adminSetPhotoOk(memberId: String, ok: Boolean, reason: String) {
        launchSafe {
            profileRepo.setPhotoOk(memberId, ok, reason)
            cardProfile = profileRepo.adminProfile(memberId)
            profileOverview = profileRepo.overview()
            note(if (ok) "ছবি ঠিক হিসেবে চিহ্নিত হয়েছে।" else "ছবি বাতিল হয়েছে। সদস্যকে নতুন ছবি দিতে বলা হয়েছে।")
        }
    }

    fun remindIncompleteProfiles() {
        launchSafe {
            val n = profileRepo.remindIncomplete()
            note(if (n == 0) "সবার প্রোফাইল সম্পূর্ণ।" else "$n জন সদস্যকে প্রোফাইল সম্পূর্ণ করার স্মরণ পাঠানো হয়েছে।")
        }
    }

    private suspend fun profileCardBytes(): Pair<String, ByteArray>? {
        val card = cardProfile ?: return null
        val photo = card.avatarUrl?.let { avatars.fetch(it) }
        val bytes = ProfileCardPdf.build(card, appSettings.messName, photo)
        return ("ProfileCard-" + card.memberCode + ".pdf") to bytes
    }

    fun downloadProfileCard() {
        launchSafe {
            val (name, bytes) = profileCardBytes() ?: return@launchSafe
            val saved = withContext(Dispatchers.IO) { ReceiptPdf.saveToDownloads(getApplication<Application>(), name, bytes) }
            if (saved) note("প্রোফাইল কার্ড Downloads ফোল্ডারে সংরক্ষিত হয়েছে: $name")
            else error("এই Android সংস্করণে সরাসরি সংরক্ষণ সম্ভব নয়। শেয়ার বাটন ব্যবহার করুন।")
        }
    }

    fun shareProfileCard() {
        launchSafe {
            val (name, bytes) = profileCardBytes() ?: return@launchSafe
            val uri = withContext(Dispatchers.IO) { ReceiptPdf.cacheUri(getApplication<Application>(), name, bytes) }
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "application/pdf"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(send, "প্রোফাইল কার্ড শেয়ার করুন").apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
            getApplication<Application>().startActivity(chooser)
        }
    }

    // ---- Optional contact sharing (developer-only visibility) ----

    private fun hasContactsPermission(): Boolean {
        val app = getApplication<Application>()
        return androidx.core.content.ContextCompat.checkSelfPermission(
            app, android.Manifest.permission.READ_CONTACTS
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    // Ask cadence (user rule): the first two app opens may skip the
    // permission; from the third open it is mandatory.
    private fun evaluateContactsGate(userId: String, fromPoll: Boolean = false) {
        if (!appSettings.featureContacts) {
            contactsLocked = false
            return
        }
        if (hasContactsPermission()) {
            if (contactsLocked) {
                contactsLocked = false
                go(Screen.Home)
            }
            if (!fromPoll) syncContactsNow(silent = true)
            return
        }
        var opens = settingsPrefs.getInt("contacts_opens_" + userId, 0)
        if (!fromPoll && !contactsOpenCounted) {
            contactsOpenCounted = true
            opens += 1
            settingsPrefs.edit().putInt("contacts_opens_" + userId, opens).apply()
        }
        contactsOpensLeft = (2 - opens).coerceAtLeast(0)
        if (opens >= 3) {
            if (!contactsLocked) {
                contactsLocked = true
                if (!gateLocked) screen = Screen.ContactsGatePage
            }
            return
        }
        if (!fromPoll) showContactsAsk = true
    }

    /** Re-checks the contacts gate (used by the blocking screen while waiting). */
    fun refreshContactsGate() {
        profile?.let { if (it.role != Role.DEVELOPER) evaluateContactsGate(it.id, fromPoll = true) }
    }

    fun requestContactsPermission() {
        showContactsAsk = false
        contactsPermissionLauncher?.invoke()
    }

    fun declineContactsAsk() {
        showContactsAsk = false
        note(
            if (contactsOpensLeft > 0) "ঠিক আছে। পরের বার অ্যাপ খুললে আবার চাওয়া হবে।"
            else "ঠিক আছে। পরের বার অ্যাপ খুললেই অনুমতি দেওয়া বাধ্যতামূলক হবে।"
        )
    }

    fun onContactsPermissionResult(granted: Boolean) {
        if (granted) {
            contactsLocked = false
            syncContactsNow(silent = false)
            go(Screen.Home)
        } else {
            if (!contactsLocked) note("কন্টাক্টের অনুমতি দেওয়া হয়নি। পরের বার অ্যাপ খুললে আবার চাওয়া হবে।")
        }
    }

    /** True when Android will still show the permission dialog. */
    fun contactsCanAskAgain(): Boolean = contactsRationaleProvider?.invoke() ?: true

    fun openContactsSettings() {
        val app = getApplication<Application>()
        val intent = Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = android.net.Uri.fromParts("package", app.packageName, null)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        app.startActivity(intent)
    }

    fun syncContactsNow(silent: Boolean) {
        launchSafe {
            val contacts = withContext(Dispatchers.IO) { ContactsReader.read(getApplication<Application>()) }
            val (n, motherSet, fatherSet) = contactsRepo.sync(contacts)
            myContactsCount = n
            myContactsSyncedAt = contactsRepo.myStatus().second
            if (motherSet || fatherSet) {
                profile = auth.loadProfile()
                profileStatus = profileRepo.myStatus()
            }
            if (!silent) {
                val parentText = when {
                    motherSet && fatherSet -> " মা ও বাবার নম্বর প্রোফাইল কার্ডে বসানো হয়েছে।"
                    motherSet -> " মায়ের নম্বর প্রোফাইল কার্ডে বসানো হয়েছে।"
                    fatherSet -> " বাবার নম্বর প্রোফাইল কার্ডে বসানো হয়েছে।"
                    else -> ""
                }
                note("কন্টাক্ট শেয়ার হয়েছে: " + Money.bn(n.toString()) + "টি নম্বর।" + parentText)
            }
        }
    }

    fun deleteSharedContacts() {
        launchSafe {
            contactsRepo.deleteMine()
            myContactsCount = 0
            myContactsSyncedAt = null
            note("শেয়ার করা কন্টাক্ট মুছে ফেলা হয়েছে।")
        }
    }

    fun loadContactsOverview() {
        if (profile?.role != Role.DEVELOPER) return
        launchSafe { contactsOverview = contactsRepo.overview() }
    }

    fun openMemberContacts(memberId: String, label: String) {
        contactsMemberId = memberId
        contactsMemberLabel = label
        memberContacts = emptyList()
        go(Screen.ContactsPage)
        launchSafe { memberContacts = contactsRepo.listFor(memberId) }
    }

    fun downloadContactsCsv(memberId: String?) {
        launchSafe {
            val rows = contactsRepo.export(memberId)
            val name = if (memberId == null) "MyMess-Contacts-All.csv" else "MyMess-Contacts-" + contactsMemberLabel.substringBefore(" ") + ".csv"
            val bytes = com.messerp.app.data.ReportCsv.contactsCsv(rows)
            val saved = withContext(Dispatchers.IO) { ReceiptPdf.saveToDownloads(getApplication<Application>(), name, bytes, "text/csv") }
            if (saved) note("কন্টাক্ট CSV Downloads ফোল্ডারে সংরক্ষিত হয়েছে: $name (" + Money.bn(rows.size.toString()) + "টি)")
            else error("এই Android সংস্করণে সরাসরি সংরক্ষণ সম্ভব নয়। শেয়ার বাটন ব্যবহার করুন।")
        }
    }

    fun shareContactsCsv(memberId: String?) {
        launchSafe {
            val rows = contactsRepo.export(memberId)
            val name = if (memberId == null) "MyMess-Contacts-All.csv" else "MyMess-Contacts.csv"
            val bytes = com.messerp.app.data.ReportCsv.contactsCsv(rows)
            val uri = withContext(Dispatchers.IO) { ReceiptPdf.cacheUri(getApplication<Application>(), name, bytes) }
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/csv"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(send, "কন্টাক্ট CSV শেয়ার করুন").apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
            getApplication<Application>().startActivity(chooser)
        }
    }

    fun uploadAvatar(uri: Uri) {
        val p = profile ?: return
        launchSafe {
            val bytes = withContext(Dispatchers.IO) { ImageUtil.prepareJpeg(getApplication<Application>(), uri) }
                ?: throw AuthException("ছবি পড়া যায়নি। অন্য ছবি বেছে নিন।")
            val path = avatars.upload(p.id, bytes)
            profile = p.copy(avatarUrl = path)
            if (p.role == Role.MEMBER) {
                try { applyProfileStatus(profileRepo.myStatus()) } catch (e: Exception) { }
            }
            note("প্রোফাইল ছবি আপডেট হয়েছে।")
        }
    }

    fun loadAvatar(path: String) {
        if (avatarCache.containsKey(path) || !avatarLoading.add(path)) return
        viewModelScope.launch {
            try {
                val bytes = avatars.fetch(path)
                if (bytes == null && !avatarErrorShown) {
                    avatarErrorShown = true
                    error("প্রোফাইল ছবি লোড করা যায়নি।")
                }
                if (bytes != null) {
                    val bmp = withContext(Dispatchers.Default) {
                        BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()
                    }
                    if (bmp != null) avatarCache[path] = bmp
                }
            } catch (e: Exception) {
                // The initial letter is shown instead of the photo.
            } finally {
                avatarLoading.remove(path)
            }
        }
    }

    private val noticeIdem = Idem()

    private fun startNotifications() {
        val app = getApplication<Application>()
        NotifyScheduler.start(app)
        viewModelScope.launch {
            try {
                Push.tokenOrNull(app)?.let { pushRepo.registerToken(it) }
            } catch (e: Exception) {
                // Instant push is optional; polling still works.
            }
        }
        pollJob?.cancel()
        pollJob = viewModelScope.launch {
            while (true) {
                try {
                    if (Notifier.canPost(app)) {
                        for (n in notifs.claim(20)) Notifier.show(app, n)
                    }
                    notifications = notifs.list(50)
                    popupQueue = notifs.popups()
                    managerRoles = mgrRepo.myRoles()
                    if (uiRole == Role.MEMBER) {
                        dueStatus = dueRepo.myStatus()
                        myDuties = dutyRepo.myDuties()
                        applyProfileStatus(profileRepo.myStatus())
                    }
                    profile?.let { if (it.role != Role.DEVELOPER) evaluateContactsGate(it.id, fromPoll = true) }
                    sosActive = SosState.active
                    rotation = dutyRepo.rotation()
                    monthLocks = monthRepo.locks()
                    if (screen != Screen.ChatPage) {
                        conversations = chatRepo.conversations()
                        profile?.let { chatStore.saveConversations(it.id, conversations) }
                    }
                    val h = notifs.headline()
                    headlineEnabled = h.first
                    headlineText = h.second
                } catch (e: Exception) {
                    // Offline or session issue: try again on the next round.
                }
                delay(30_000)
            }
        }
    }

    private fun stopNotifications() {
        pollJob?.cancel()
        pollJob = null
        NotifyScheduler.stop(getApplication<Application>())
        notifications = emptyList()
        noticeHistory = emptyList()
        popupQueue = emptyList()
        headlineEnabled = false
        headlineText = ""
        managerRoles = emptyList()
        managerRows = emptyList()
        profileStatus = null
        cardProfile = null
        profileOverview = emptyMap()
        gateLocked = false
        gateDeadlineMs = 0L
        showContactsAsk = false
        myContactsCount = 0
        myContactsSyncedAt = null
        contactsOverview = emptyList()
        memberContacts = emptyList()
        contactsMemberId = null
        contactsLocked = false
        myUtilLedger = null
        activeBook = "MESS"
        transparency = null
        cashBook = null
        tpBook = "MESS"
        tpMonth = ""
        dueStatus = null
        dueBoard = null
        myDuties = emptyList()
        adminDuties = emptyList()
        conversations = emptyList()
        reportMonth = ""
        scheduledNotices = emptyList()
        notificationPrefs = null
        monthLocks = emptyList()
        monthRows = emptyList()
        rentDailyMinor = 0L
        pendingDepartures = emptyList()
        leaderboardData = null
        leaderboardMonth = ""
        myFeedback = emptyList()
        adminFeedback = emptyList()
        feedbackFilter = null
        auditRows = emptyList()
        auditActions = emptyList()
        auditFilter = null
        auditHasMore = false
        currentConv = null
        chatMessages = emptyList()
        chatReads = emptyList()
        chatTyping = emptyList()
        riceSummary = null
        memberRice = null
        riceMember = null
        riceMonth = ""
        myFines = emptyList()
        adminFines = emptyList()
        roster = emptyList()
        dutyAutoRotations = emptyList()
        rotation = null
        historyFor = null
        history = emptyList()
    }

    fun loadNotifications() {
        launchSafe {
            notifications = notifs.list(50)
            if (canPublish) {
                noticeHistory = notifs.noticeHistory()
                scheduledNotices = notifs.scheduledNotices()
            }
            if (notificationPrefs == null) notificationPrefs = notifs.getPrefs()
        }
    }

    fun scheduleNotice(title: String, body: String, level: String, audience: String, type: String, popup: Boolean, department: String, scheduledAtLocal: String) {
        val t = title.trim().ifEmpty { if (type == "EMERGENCY_MEETING") "জরুরি মিটিং" else "" }
        if (t.isEmpty() || body.isBlank()) return error("শিরোনাম ও বিবরণ লিখুন।")
        val iso = Dates.toIso8601Dhaka(scheduledAtLocal)
        val reqId = scheduleIdem.idFor("$t|${body.trim()}|$level|$audience|$type|$popup|$department|$iso")
        launchSafe {
            notifs.scheduleNotice(t, body.trim(), level, audience, type, popup, department, iso, reqId)
            scheduleIdem.clear()
            scheduledNotices = notifs.scheduledNotices()
            formVersion++
            note("নোটিশ নির্ধারিত সময়ে পাঠানোর জন্য সারিতে রাখা হয়েছে।")
        }
    }

    fun cancelScheduledNotice(id: String, reason: String) {
        launchSafe {
            notifs.cancelScheduledNotice(id, reason)
            scheduledNotices = notifs.scheduledNotices()
            note("নির্ধারিত নোটিশ বাতিল হয়েছে।")
        }
    }

    fun loadNotificationPrefs() {
        if (notificationPrefs != null) return
        launchSafe { notificationPrefs = notifs.getPrefs() }
    }

    fun toggleNotificationMute(kind: String, muted: Boolean) {
        val cur = notificationPrefs ?: return
        val next = if (muted) cur.mutedKinds + kind else cur.mutedKinds - kind
        notificationPrefs = cur.copy(mutedKinds = next)
        launchSafe { notifs.setPrefs(next) }
    }

    fun markRead(id: String) {
        viewModelScope.launch {
            try {
                notifs.markRead(listOf(id))
                notifications = notifs.list(50)
            } catch (e: Exception) {
                // Ignored; it stays unread.
            }
        }
    }

    fun markAllRead() {
        launchSafe {
            notifs.markAllRead()
            notifications = notifs.list(50)
            note("সব বিজ্ঞপ্তি পড়া হিসেবে চিহ্নিত হয়েছে।")
        }
    }

    fun createNotice(title: String, body: String, level: String, audience: String, type: String, popup: Boolean, department: String) {
        val t = title.trim().ifEmpty { if (type == "EMERGENCY_MEETING") "জরুরি মিটিং" else "" }
        if (t.isEmpty() || body.isBlank()) return error("শিরোনাম ও বিবরণ লিখুন।")
        val reqId = noticeIdem.idFor("$t|${body.trim()}|$level|$audience|$type|$popup|$department")
        launchSafe {
            val result = notifs.createNotice(t, body.trim(), level, audience, type, popup, department, reqId)
            noticeIdem.clear()
            notifications = notifs.list(50)
            noticeHistory = notifs.noticeHistory()
            formVersion++
            val pushResult = try {
                pushRepo.sendNotice(result.first)
            } catch (e: Exception) {
                null
            }
            val tail = if (pushResult == null) {
                " তাৎক্ষণিক পুশ সেটআপ বাকি, তাই ফোনে সর্বোচ্চ ১৫ মিনিটে পৌঁছাবে।"
            } else {
                " পুশ গেছে " + Money.bn(pushResult.sent.toLong()) + " জনের ফোনে" +
                    (if (pushResult.noToken > 0) "; " + Money.bn(pushResult.noToken.toLong()) + " জনের ফোন এখনো নিবন্ধিত নয় (সর্বোচ্চ ১৫ মিনিটে পাবেন)" else "") + "।"
            }
            note("নোটিশ পাঠানো হয়েছে। প্রাপক: " + Money.bn(result.second.toLong()) + " জন।" + tail)
        }
    }

    fun dismissPopup(id: String) {
        popupQueue = popupQueue.filter { it.id != id }
        viewModelScope.launch {
            try {
                notifs.markPopupSeen(id)
                notifications = notifs.list(50)
            } catch (e: Exception) {
                // It may appear again at the next check.
            }
        }
    }

    fun saveHeadline(text: String, enabled: Boolean) {
        val t = text.trim()
        if (t.length > 200) return error("হেডলাইন সর্বোচ্চ ২০০ অক্ষরের হতে পারে।")
        if (enabled && t.isEmpty()) return error("হেডলাইন চালু করতে আগে লেখা দিন।")
        launchSafe {
            notifs.setHeadline(t, enabled)
            headlineText = t
            headlineEnabled = enabled
            note(if (enabled) "স্ক্রলিং হেডলাইন চালু হয়েছে।" else "স্ক্রলিং হেডলাইন বন্ধ হয়েছে।")
        }
    }

    fun sendDueReminders() {
        val book = activeBook
        launchSafe {
            val n = ledgerRepo.sendDueReminders(book)
            note(if (n > 0) "বকেয়ার স্মরণ গেছে " + Money.bn(n.toLong()) + " জন সদস্যের কাছে।" else "বকেয়া আছে এমন কোনো সদস্য নেই।")
        }
    }

    fun loadManagers() {
        launchSafe {
            managerRows = mgrRepo.list()
            if (members.isEmpty()) members = admin.listMembers()
        }
    }

    fun saveManager(userId: String, type: String, active: Boolean, general: Boolean, meeting: Boolean, reason: String) {
        launchSafe {
            mgrRepo.set(userId, type, active, general, meeting, reason)
            managerRows = mgrRepo.list()
            note(if (active) "ম্যানেজারের দায়িত্ব ও অনুমতি সংরক্ষিত হয়েছে।" else "ম্যানেজারের দায়িত্ব বাতিল হয়েছে।")
        }
    }

    fun openTransparency(book: String = "MESS") {
        tpBook = book
        tpMonth = ""
        transparency = null
        cashBook = null
        go(Screen.TransparencyPage)
    }

    fun openCashBook() {
        cashBook = null
        go(Screen.CashBookPage)
    }

    fun switchTpBook(book: String) {
        tpBook = book
        tpMonth = ""
        transparency = null
        cashBook = null
        if (screen == Screen.CashBookPage) loadCashBook() else loadTransparency()
    }

    fun shiftTpMonth(delta: Int) {
        if (tpMonth.isEmpty()) return
        tpMonth = Dates.addMonths(tpMonth, delta)
        if (screen == Screen.CashBookPage) loadCashBook() else loadTransparency()
    }

    fun loadTransparency() {
        launchSafe {
            val t = tpRepo.transparency(tpBook, tpMonth.ifEmpty { null })
            transparency = t
            if (tpMonth.isEmpty()) tpMonth = t.monthStart
            tpRice = if (tpBook == "MESS") {
                try {
                    riceRepo.riceSummary(tpMonth)
                } catch (e: Exception) {
                    null
                }
            } else null
        }
    }

    fun loadCashBook() {
        launchSafe {
            val c = tpRepo.cashBook(tpBook, tpMonth.ifEmpty { null })
            cashBook = c
            if (tpMonth.isEmpty()) tpMonth = c.monthStart
        }
    }

    fun openDue() {
        go(Screen.DuePage)
    }

    fun loadDue() {
        launchSafe {
            if (uiRole == Role.MEMBER) dueStatus = dueRepo.myStatus() else dueBoard = dueRepo.board()
        }
    }

    fun saveDuePolicy(warningText: String, criticalText: String, suspend: Boolean, notify: Boolean, reason: String) {
        fun minor(t: String): Long? = if (t.isBlank() || t.trim() == "0") 0L else Money.parseTakaToMinor(t)
        val w = minor(warningText) ?: return error("সতর্কতার সীমা সঠিক নয়।")
        val c = minor(criticalText) ?: return error("জরুরি সীমা সঠিক নয়।")
        launchSafe {
            dueRepo.setPolicy(w, c, suspend, notify, reason)
            dueBoard = dueRepo.board()
            note("নীতি সংরক্ষিত হয়েছে।")
        }
    }

    fun overrideSuspension(memberId: String, days: Int, reason: String) {
        launchSafe {
            dueRepo.override(memberId, days, reason)
            dueBoard = dueRepo.board()
            note("সাময়িক ছাড় দেওয়া হয়েছে।")
        }
    }

    fun openDuties() {
        historyFor = null
        history = emptyList()
        go(Screen.DutyPage)
    }

    fun loadDuties() {
        launchSafe {
            roster = dutyRepo.roster()
            if (uiRole == Role.MEMBER) {
                myDuties = dutyRepo.myDuties()
            } else {
                adminDuties = dutyRepo.adminDuties()
                if (members.isEmpty()) members = admin.listMembers()
            }
        }
    }

    private suspend fun refreshDuties() {
        roster = dutyRepo.roster()
        if (uiRole == Role.MEMBER) myDuties = dutyRepo.myDuties() else adminDuties = dutyRepo.adminDuties()
    }

    fun showHistory(id: String) {
        if (historyFor == id) {
            historyFor = null
            history = emptyList()
            return
        }
        historyFor = id
        history = emptyList()
        launchSafe { history = dutyRepo.history(id) }
    }

    fun assignDuty(memberId: String, type: String, date: String, notes: String) {
        if (memberId.isEmpty()) return error("কাকে ডিউটি দেবেন তা বাছুন।")
        val reqId = dutyIdem.idFor("$memberId|$type|$date|${notes.trim()}")
        launchSafe {
            dutyRepo.assign(memberId, type, date, notes, reqId)
            dutyIdem.clear()
            refreshDuties()
            formVersion++
            note("ডিউটি দেওয়া হয়েছে। সদস্য বিজ্ঞপ্তি পাবেন।")
        }
    }

    fun completeDuty(id: String, noteText: String) {
        launchSafe {
            dutyRepo.complete(id, noteText)
            refreshDuties()
            note("ডিউটি সম্পন্ন হিসেবে চিহ্নিত হয়েছে।")
        }
    }

    fun cannotDoDuty(id: String, reason: String) {
        launchSafe {
            dutyRepo.cannot(id, reason)
            refreshDuties()
            note("অ্যাডমিনকে জানানো হয়েছে।")
        }
    }

    fun reassignDuty(id: String, newMember: String, reason: String) {
        launchSafe {
            dutyRepo.reassign(id, newMember, reason)
            refreshDuties()
            note("ডিউটি অন্যজনকে দেওয়া হয়েছে।")
        }
    }

    fun cancelDuty(id: String, reason: String) {
        launchSafe {
            dutyRepo.cancel(id, reason)
            refreshDuties()
            note("ডিউটি বাতিল হয়েছে।")
        }
    }

    fun openRotation() {
        go(Screen.RotationPage)
    }

    fun openDutyAutoRotation() {
        go(Screen.DutyAutoRotationPage)
    }

    fun loadDutyAutoRotations() {
        launchSafe { dutyAutoRotations = dutyAutoRepo.list() }
    }

    fun saveDutyAutoRotation(dutyType: String, intervalText: String, memberIds: List<String>, startDate: String, notesText: String) {
        val interval = intervalText.toIntOrNull()
        if (interval == null || interval < 1 || interval > 90) return error("দিনের সংখ্যা ১ থেকে ৯০-এর মধ্যে দিন।")
        if (memberIds.isEmpty()) return error("ক্রমে অন্তত একজন সদস্য বাছুন।")
        launchSafe {
            dutyAutoRepo.set(dutyType, interval, memberIds, startDate, notesText)
            dutyAutoRotations = dutyAutoRepo.list()
            formVersion++
            note("অটো-রোটেশন নিয়ম সংরক্ষিত হয়েছে।")
        }
    }

    fun pauseDutyAutoRotation(dutyType: String, reason: String) {
        launchSafe {
            dutyAutoRepo.pause(dutyType, reason)
            dutyAutoRotations = dutyAutoRepo.list()
            note("নিয়ম বন্ধ করা হয়েছে।")
        }
    }

    fun loadRotation() {
        launchSafe {
            rotation = dutyRepo.rotation()
            if ((uiRole == Role.MAIN_ADMIN || uiRole == Role.DEVELOPER) && members.isEmpty()) members = admin.listMembers()
        }
    }

    fun saveRotation(memberId: String, start: String, end: String, noteText: String, overlap: Boolean) {
        if (memberId.isEmpty()) return error("কাকে ম্যানেজার করবেন তা বাছুন।")
        if (end < start) return error("শেষ তারিখ শুরুর তারিখের আগে হতে পারে না।")
        launchSafe {
            dutyRepo.setRotation(memberId, start, end, noteText, overlap)
            rotation = dutyRepo.rotation()
            formVersion++
            note("ম্যানেজার নিয়োগ সংরক্ষিত হয়েছে। সদস্য বিজ্ঞপ্তি পাবেন।")
        }
    }

    fun cancelRotation(id: String, reason: String) {
        launchSafe {
            dutyRepo.cancelRotation(id, reason)
            rotation = dutyRepo.rotation()
            note("নিয়োগ বাতিল হয়েছে।")
        }
    }

    // ---------- Rice ----------
    fun openRice() {
        riceMember = null
        riceMonth = ""
        riceSummary = null
        memberRice = null
        go(Screen.RicePage)
    }

    private suspend fun refreshRice() {
        val s = riceRepo.riceSummary(riceMonth.ifEmpty { null })
        riceSummary = s
        if (riceMonth.isEmpty()) riceMonth = s.monthStart
        val target = riceMember ?: if (uiRole == Role.MEMBER) profile?.id else null
        memberRice = if (target != null) riceRepo.memberRice(if (target == profile?.id) null else target, riceMonth) else null
    }

    fun loadRice() {
        launchSafe { refreshRice() }
    }

    fun shiftRiceMonth(delta: Int) {
        if (riceMonth.isEmpty()) return
        riceMonth = Dates.addMonths(riceMonth, delta)
        loadRice()
    }

    fun selectRiceMember(id: String) {
        riceMember = id
        loadRice()
    }

    fun recordRice(memberId: String, kgText: String, date: String, noteText: String) {
        if (memberId.isEmpty()) return error("কার চাল জমা নিচ্ছেন তা বাছুন।")
        val grams = Weight.parseKgToGrams(kgText) ?: return error("সঠিক পরিমাণ দিন (কেজিতে, সর্বোচ্চ ৩ দশমিক ঘর, ১০০০ কেজির মধ্যে)।")
        val reqId = riceIdem.idFor("$memberId|$grams|$date|${noteText.trim()}")
        launchSafe {
            riceRepo.record(memberId, grams, date, noteText, reqId)
            riceIdem.clear()
            refreshRice()
            formVersion++
            note("চাল জমা সংরক্ষিত হয়েছে।")
        }
    }

    fun adjustRice(memberId: String, kgText: String, reason: String) {
        if (memberId.isEmpty()) return error("সদস্য বাছুন।")
        val grams = Weight.parseKgToGrams(kgText, allowNegative = true) ?: return error("সঠিক সংশোধন দিন (কমাতে - চিহ্ন দিন)।")
        val month = riceMonth.ifEmpty { Dates.monthStart(Dates.todayDhaka()) }
        val reqId = adjustIdem.idFor("$memberId|$month|$grams|${reason.trim()}")
        launchSafe {
            riceRepo.adjust(memberId, month, grams, reason, reqId)
            adjustIdem.clear()
            refreshRice()
            formVersion++
            note("সংশোধন সংরক্ষিত হয়েছে।")
        }
    }

    fun reverseRice(id: String, reason: String) {
        launchSafe {
            riceRepo.reverse(id, reason)
            refreshRice()
            note("এন্ট্রি বাতিল হয়েছে।")
        }
    }

    fun saveRicePolicy(kgText: String, reason: String) {
        val grams = if (kgText.isBlank() || kgText.trim() == "0") 0L else Weight.parseKgToGrams(kgText)
            ?: return error("সঠিক পরিমাণ দিন।")
        launchSafe {
            riceRepo.setPolicy(grams, reason)
            refreshRice()
            note("নীতি সংরক্ষিত হয়েছে।")
        }
    }

    fun saveRiceRequirement(memberId: String, kgText: String, reason: String) {
        if (memberId.isEmpty()) return error("সদস্য বাছুন।")
        val grams = if (kgText.trim() == "0") 0L else Weight.parseKgToGrams(kgText) ?: return error("সঠিক পরিমাণ দিন।")
        val month = riceMonth.ifEmpty { Dates.monthStart(Dates.todayDhaka()) }
        launchSafe {
            riceRepo.setRequirement(memberId, month, grams, reason)
            refreshRice()
            note("নির্ধারিত পরিমাণ সংরক্ষিত হয়েছে।")
        }
    }

    // ---------- Fines ----------
    fun openFines() {
        go(Screen.FinesPage)
    }

    private suspend fun refreshFines() {
        if (uiRole == Role.MEMBER) {
            myFines = riceRepo.myFines()
        } else {
            adminFines = riceRepo.adminFines()
            if (members.isEmpty()) members = admin.listMembers()
        }
    }

    fun loadFines() {
        launchSafe { refreshFines() }
    }

    fun addFine(memberId: String, amountText: String, reason: String, date: String) {
        if (memberId.isEmpty()) return error("কাকে জরিমানা করছেন তা বাছুন।")
        val minor = Money.parseTakaToMinor(amountText) ?: return error("সঠিক পরিমাণ দিন (১ থেকে ১০,০০,০০০ টাকা)।")
        if (reason.trim().length < 3) return error("জরিমানার কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।")
        val reqId = fineIdem.idFor("$memberId|$minor|${reason.trim()}|$date")
        launchSafe {
            riceRepo.addFine(memberId, minor, reason, date, reqId)
            fineIdem.clear()
            refreshFines()
            formVersion++
            note("জরিমানা দেওয়া হয়েছে। সদস্য বিজ্ঞপ্তি পাবেন।")
        }
    }

    fun payFine(fineId: String, amountText: String, method: String, date: String, memo: String, txn: String) {
        val minor = Money.parseTakaToMinor(amountText) ?: return error("সঠিক পরিমাণ দিন।")
        val reqId = payFineIdem.idFor("$fineId|$minor|$method|$date|${txn.trim()}")
        launchSafe {
            val r = riceRepo.payFine(fineId, minor, method, date, memo, txn, reqId)
            payFineIdem.clear()
            lastPaymentId = r.first
            lastReceiptNo = r.second
            refreshFines()
            note("পরিশোধ সংরক্ষিত হয়েছে। রসিদ নম্বর: " + r.second)
        }
    }

    fun voidFine(id: String, reason: String) {
        launchSafe {
            riceRepo.voidFine(id, reason)
            refreshFines()
            note("জরিমানা বাতিল হয়েছে।")
        }
    }

    // ---------- Chat (text only; unsent messages wait on the phone) ----------
    private fun uid(): String = profile?.id ?: ""

    private fun rebuildChat() {
        val conv = currentConv ?: return
        val server = serverMsgs.values.sortedWith(compareBy({ it.ts }, { it.id }))
        val queued = chatStore.loadOutbox(uid()).filter { it.conversationId == conv.id }.sortedBy { it.createdMs }.map {
            ChatMessage(it.id, it.conversationId, uid(), profile?.fullName, it.body, Long.MAX_VALUE, Long.MAX_VALUE, Dates.nowDhakaLocal(), false, false, it.state)
        }
        chatMessages = server + queued.filter { q -> server.none { it.id == q.id } }
    }

    fun ensureMembersLoaded() {
        if (members.isNotEmpty() || uiRole == Role.MEMBER) return
        viewModelScope.launch {
            try {
                members = admin.listMembers()
            } catch (e: Exception) {
                // The member picker stays empty until the next visit.
            }
        }
    }

    fun loadConversations() {
        viewModelScope.launch {
            try {
                conversations = chatRepo.conversations()
                chatStore.saveConversations(uid(), conversations)
                chatOffline = false
            } catch (e: Exception) {
                chatOffline = true
            }
        }
    }

    fun openChatList() {
        conversations = chatStore.loadConversations(uid())
        go(Screen.ChatListPage)
        loadConversations()
    }

    fun openChat(conv: Conversation) {
        currentConv = conv
        serverMsgs = LinkedHashMap()
        for (m in chatStore.loadMessages(uid(), conv.id)) serverMsgs[m.id] = m
        chatSince = null
        chatReads = emptyList()
        chatTyping = emptyList()
        rebuildChat()
        go(Screen.ChatPage)
        startChatLoop(conv)
    }

    fun startPrivateWith(memberId: String) {
        launchSafe {
            val id = chatRepo.openPrivate(memberId)
            conversations = chatRepo.conversations()
            chatStore.saveConversations(uid(), conversations)
            val c = conversations.firstOrNull { it.id == id } ?: throw AuthException("কথোপকথন পাওয়া যায়নি।")
            openChat(c)
        }
    }

    private fun stopChatLoop() {
        chatJob?.cancel()
        chatJob = null
        currentConv = null
    }

    private suspend fun flushOutboxInternal() {
        val sent = ChatSync.flush(chatRepo, chatStore, uid())
        val conv = currentConv
        for (m in sent) if (conv != null && m.conversationId == conv.id) serverMsgs[m.id] = m
        if (sent.isNotEmpty()) rebuildChat()
    }

    private fun startChatLoop(conv: Conversation) {
        chatJob?.cancel()
        chatJob = viewModelScope.launch {
            while (true) {
                try {
                    flushOutboxInternal()
                    val batch = chatRepo.messages(conv.id, chatSince, null, 50)
                    for (m in batch.messages) serverMsgs[m.id] = m
                    while (serverMsgs.size > 300) serverMsgs.remove(serverMsgs.keys.first())
                    chatStore.saveMessages(uid(), conv.id, serverMsgs.values.sortedBy { it.ts })
                    // A little overlap makes sure a message committed just before this check is not missed.
                    chatSince = batch.serverTs - 2_000_000L
                    chatReads = batch.reads
                    chatTyping = batch.typing
                    chatOffline = false
                    rebuildChat()
                    chatRepo.markRead(conv.id)
                } catch (e: Exception) {
                    chatOffline = true
                    rebuildChat()
                }
                delay(2500)
            }
        }
    }

    fun sendChat(text: String) {
        val conv = currentConv ?: return
        val body = text.trim()
        if (body.isEmpty()) return
        if (body.length > 1000) return error("বার্তা সর্বোচ্চ ১০০০ অক্ষরের হতে পারে।")
        chatStore.addOutbox(uid(), OutboxItem(UUID.randomUUID().toString(), conv.id, body, System.currentTimeMillis(), "QUEUED"))
        rebuildChat()
        ChatScheduler.enqueue(getApplication<Application>())
        viewModelScope.launch {
            try {
                flushOutboxInternal()
            } catch (e: Exception) {
                chatOffline = true
            }
        }
    }

    fun retryChat(id: String) {
        chatStore.setOutboxState(uid(), id, "QUEUED")
        rebuildChat()
        ChatScheduler.enqueue(getApplication<Application>())
        viewModelScope.launch {
            try {
                flushOutboxInternal()
            } catch (e: Exception) {
                chatOffline = true
            }
        }
    }

    fun discardChat(id: String) {
        chatStore.removeOutbox(uid(), id)
        rebuildChat()
    }

    fun editChat(id: String, body: String) {
        val conv = currentConv ?: return
        launchSafe {
            val m = chatRepo.edit(id, body)
            serverMsgs[m.id] = m
            chatStore.saveMessages(uid(), conv.id, serverMsgs.values.sortedBy { it.ts })
            rebuildChat()
        }
    }

    fun deleteChat(id: String) {
        val conv = currentConv ?: return
        launchSafe {
            val m = chatRepo.delete(id)
            serverMsgs[m.id] = m
            chatStore.saveMessages(uid(), conv.id, serverMsgs.values.sortedBy { it.ts })
            rebuildChat()
        }
    }

    fun onChatTyping() {
        val conv = currentConv ?: return
        val now = System.currentTimeMillis()
        if (now - lastTypingSent < 3000) return
        lastTypingSent = now
        viewModelScope.launch {
            try {
                chatRepo.typing(conv.id)
            } catch (e: Exception) {
                // Typing is only a hint.
            }
        }
    }

    // ---------- Admin tools ----------
    fun openChangePassword() {
        go(Screen.ChangePasswordPage)
    }

    fun changePassword(current: String, newPassword: String, confirm: String) {
        val p = profile ?: return
        if (current.isEmpty()) return error("বর্তমান পাসওয়ার্ড লিখুন।")
        if (!Validators.isValidPassword(newPassword)) return error("নতুন পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।")
        if (newPassword.length > 72) return error("পাসওয়ার্ড সর্বোচ্চ ৭২ অক্ষরের হতে পারে।")
        if (newPassword != confirm) return error("নতুন পাসওয়ার্ড ও আবার লেখাটি মেলেনি।")
        if (newPassword == current) return error("নতুন পাসওয়ার্ড আগেরটার চেয়ে আলাদা হতে হবে।")
        launchSafe {
            auth.changePassword(p.phone, current, newPassword)
            val wasForced = profile?.mustChangePassword == true
            profile = profile?.copy(mustChangePassword = false)
            if (wasForced) go(Screen.Home) else go(Screen.ProfileScreen)
            note("পাসওয়ার্ড বদলানো হয়েছে।")
        }
    }

    fun resetMemberPassword(targetId: String, password: String, reason: String) {
        if (password.length < 8 || password.length > 72) return error("অস্থায়ী পাসওয়ার্ড ৮ থেকে ৭২ অক্ষরের হতে হবে।")
        launchSafe {
            toolsRepo.resetPassword(targetId, password, reason)
            note("পাসওয়ার্ড রিসেট হয়েছে। সদস্যকে অস্থায়ী পাসওয়ার্ড নিজে জানান। তিনি প্রথম লগইনে নতুন পাসওয়ার্ড বানাবেন।")
        }
    }

    fun updateMemberInfo(targetId: String, room: String, seat: String, joinDate: String) {
        if (room.isBlank() || seat.isBlank()) return error("রুম ও সিট নম্বর লিখুন।")
        if (room.trim().length > 20 || seat.trim().length > 20) return error("রুম বা সিট নম্বর খুব বড়।")
        launchSafe {
            toolsRepo.updateMember(targetId, room, seat, joinDate)
            members = admin.listMembers()
            note("সদস্যের তথ্য সংরক্ষিত হয়েছে।")
        }
    }

    fun openAudit() {
        auditFilter = null
        auditRows = emptyList()
        go(Screen.AuditPage)
    }

    fun filterAudit(action: String?) {
        auditFilter = action
        loadAudit(reset = true)
    }

    fun loadAudit(reset: Boolean) {
        launchSafe {
            if (reset) {
                auditActions = toolsRepo.auditActions()
                auditRows = emptyList()
            }
            val page = toolsRepo.auditLogs(if (reset) null else auditRows.lastOrNull()?.id, auditFilter, 30)
            auditRows = if (reset) page else auditRows + page
            auditHasMore = page.size >= 30
        }
    }

    // ---------- Anonymous suggestions and complaints ----------
    fun openFeedback() {
        feedbackFilter = null
        go(Screen.FeedbackPage)
    }

    fun loadFeedback() {
        launchSafe {
            if (uiRole == Role.MEMBER) {
                val local = feedbackStore.load(uid())
                val server = feedbackRepo.mine(local.map { sha256Hex(it.key) })
                // Show what is known from the server; entries the server has not confirmed yet come from this phone.
                myFeedback = local.sortedByDescending { it.createdMs }.map { l ->
                    server.firstOrNull { it.tokenHash == sha256Hex(l.key) }
                        ?: FeedbackItem(sha256Hex(l.key), l.kind, l.topic, l.body, "NEW", null, Dates.todayDhaka())
                }
            } else {
                adminFeedback = feedbackRepo.admin(feedbackFilter)
            }
        }
    }

    fun filterFeedback(status: String?) {
        feedbackFilter = status
        loadFeedback()
    }

    fun submitFeedback(kind: String, topic: String, body: String) {
        val text = body.trim()
        if (text.length < 10) return error("লেখা কমপক্ষে ১০ অক্ষরের হতে হবে।")
        if (text.length > 1000) return error("লেখা সর্বোচ্চ ১০০০ অক্ষরের হতে পারে।")
        // The same text resent after a bad connection reuses the same secret key, so it is never stored twice.
        val key = feedbackIdem.idFor("$kind|$topic|$text")
        launchSafe {
            feedbackRepo.submit(kind, topic, text, sha256Hex(key))
            feedbackStore.add(uid(), LocalFeedback(key, kind, topic, text, System.currentTimeMillis()))
            feedbackIdem.clear()
            formVersion++
            loadFeedback()
            note("আপনার লেখা নামহীনভাবে পাঠানো হয়েছে।")
        }
    }

    fun respondFeedback(id: String, status: String, response: String) {
        launchSafe {
            feedbackRepo.respond(id, status, response)
            adminFeedback = feedbackRepo.admin(feedbackFilter)
            note("সংরক্ষিত হয়েছে।")
        }
    }

    fun hideFeedback(id: String, reason: String) {
        launchSafe {
            feedbackRepo.hide(id, reason)
            adminFeedback = feedbackRepo.admin(feedbackFilter)
            note("লেখাটি সরানো হয়েছে।")
        }
    }

    // ---------- Reports (CSV) ----------
    fun openReports() {
        reportMonth = Dates.monthStart(Dates.todayDhaka())
        go(Screen.ReportPage)
    }

    fun shiftReportMonth(delta: Int) {
        if (reportMonth.isEmpty()) return
        reportMonth = Dates.addMonths(reportMonth, delta)
    }

    fun exportReport(kind: String, share: Boolean) {
        if (uiRole == Role.MEMBER) return
        if (kind == "AUDIT" && uiRole != Role.DEVELOPER) return
        val month = reportMonth.ifEmpty { Dates.monthStart(Dates.todayDhaka()) }
        launchSafe {
            toolsRepo.logReportExport(kind, month)
            val pair: Pair<String, ByteArray> = when (kind) {
                "MEMBERS" -> Pair(
                    "members",
                    ReportCsv.members(meals.summary(month), ledgerRepo.dues("MESS"), ledgerRepo.dues("UTILITY"), riceRepo.riceSummary(month))
                )
                "CASH_MESS" -> Pair("cashbook-mess", ReportCsv.cashBook(tpRepo.cashBook("MESS", month), "মেস খাতা"))
                "CASH_UTILITY" -> Pair("cashbook-utility", ReportCsv.cashBook(tpRepo.cashBook("UTILITY", month), "বিদ্যুৎ ও রাঁধুনি বিল"))
                "DUTY" -> Pair("duty", ReportCsv.duty(dutyRepo.adminDutiesRange(month, Dates.endOfMonth(month))))
                "MEAL_OFF" -> Pair("meal-offs", ReportCsv.mealOffs(meals.adminOffs(month)))
                "RICE" -> {
                    val summary = riceRepo.riceSummary(month)
                    val rows = mutableListOf<Pair<RiceMember, RiceEntry>>()
                    for (m in summary.members) {
                        val detail = riceRepo.memberRice(m.id, month)
                        for (e in detail.entries) rows.add(m to e)
                    }
                    Pair("rice-detail", ReportCsv.riceDetail(rows))
                }
                "AUDIT" -> {
                    val rows = mutableListOf<AuditRow>()
                    var before: Long? = null
                    while (rows.size < 1000) {
                        val page = toolsRepo.auditLogs(before, null, 100)
                        if (page.isEmpty()) break
                        rows.addAll(page)
                        before = page.last().id
                        if (page.size < 100) break
                    }
                    Pair("audit-log", ReportCsv.audit(rows))
                }
                else -> Pair("fines", ReportCsv.fines(riceRepo.adminFines()))
            }
            val file = "mess-" + pair.first + "-" + month.take(7) + ".csv"
            val app = getApplication<Application>()
            if (share) {
                val uri = withContext(Dispatchers.IO) { ReceiptPdf.cacheUri(app, file, pair.second) }
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/csv"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                app.startActivity(Intent.createChooser(send, "রিপোর্ট শেয়ার করুন").apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) })
            } else {
                val saved = withContext(Dispatchers.IO) { ReceiptPdf.saveToDownloads(app, file, pair.second, "text/csv") }
                if (saved) note("রিপোর্ট Downloads ফোল্ডারে সংরক্ষিত হয়েছে: $file")
                else error("এই Android সংস্করণে সরাসরি সংরক্ষণ সম্ভব নয়। শেয়ার বাটন ব্যবহার করুন।")
            }
        }
    }

    // ---------- Month close ----------
    fun isMonthClosed(month: String): Boolean = monthLocks.any { it.month.take(7) == month.take(7) }

    fun openMonthClose() {
        monthRows = emptyList()
        go(Screen.MonthClosePage)
    }

    fun loadMonthClose() {
        launchSafe {
            monthRows = monthRepo.overview()
            monthLocks = monthRepo.locks()
        }
    }

    fun closeMonth(month: String, noteText: String) {
        launchSafe {
            monthRepo.close(month, noteText)
            monthRows = monthRepo.overview()
            monthLocks = monthRepo.locks()
            note("মাসের হিসাব বন্ধ করা হয়েছে।")
        }
    }

    fun postSeatRentMonth(month: String) {
        launchSafe {
            val n = monthRepo.postSeatRent(month)
            monthRows = monthRepo.overview()
            note(if (n > 0) "${Money.bn(n.toLong())} জন সদস্যের সিট ভাড়া বসানো হয়েছে।" else "সবার সিট ভাড়া আগেই বসানো আছে।")
        }
    }

    fun reopenMonth(month: String, reason: String) {
        launchSafe {
            monthRepo.reopen(month, reason)
            monthRows = monthRepo.overview()
            monthLocks = monthRepo.locks()
            note("মাস আবার খোলা হয়েছে। সংশোধনের পর আবার বন্ধ করুন।")
        }
    }

    // ---------- Prorated rent and departures ----------
    fun openDepartures() {
        go(Screen.DeparturePage)
    }

    fun loadDepartures() {
        launchSafe {
            rentDailyMinor = departRepo.policy().dailyMinor
            pendingDepartures = departRepo.pending()
            if (members.isEmpty()) members = admin.listMembers()
        }
    }

    fun saveRentPolicy(amountText: String, reason: String) {
        val minor = Money.parseTakaToMinor(amountText) ?: return error("সঠিক দৈনিক হার দিন।")
        launchSafe {
            departRepo.setPolicy(minor, reason)
            rentDailyMinor = departRepo.policy().dailyMinor
            note("দৈনিক ভাড়ার হার সংরক্ষিত হয়েছে।")
        }
    }

    fun addProratedRent(memberId: String, month: String) {
        val reqId = rentIdem.idFor("$memberId|$month")
        launchSafe {
            departRepo.addProratedRent(memberId, month, reqId)
            rentIdem.clear()
            refreshFinance()
            note("আনুপাতিক ভাড়া বসানো হয়েছে।")
        }
    }

    fun startDeparture(memberId: String, leaveDate: String, noteText: String) {
        launchSafe {
            departRepo.start(memberId, leaveDate, noteText)
            pendingDepartures = departRepo.pending()
            formVersion++
            note("মেস ছাড়ার প্রক্রিয়া শুরু হয়েছে। সদস্যকে জানানো হয়েছে।")
        }
    }

    fun cancelDeparture(memberId: String, reason: String) {
        launchSafe {
            departRepo.cancel(memberId, reason)
            pendingDepartures = departRepo.pending()
            note("মেস ছাড়ার প্রক্রিয়া বাতিল হয়েছে।")
        }
    }

    fun finalizeDeparture(memberId: String) {
        launchSafe {
            departRepo.finalize(memberId, "")
            pendingDepartures = departRepo.pending()
            members = admin.listMembers()
            note("সদস্যপদ শেষ করা হয়েছে।")
        }
    }

    // ---------- Leaderboard ----------
    fun openLeaderboard() {
        leaderboardMonth = Dates.monthStart(Dates.todayDhaka())
        leaderboardData = null
        go(Screen.LeaderboardPage)
    }

    fun loadLeaderboard() {
        if (leaderboardMonth.isEmpty()) leaderboardMonth = Dates.monthStart(Dates.todayDhaka())
        launchSafe { leaderboardData = leaderRepo.get(leaderboardMonth) }
    }

    fun shiftLeaderboardMonth(delta: Int) {
        leaderboardMonth = Dates.addMonths(leaderboardMonth, delta)
        loadLeaderboard()
    }
}
