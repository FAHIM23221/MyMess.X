package com.messerp.app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.core.content.ContextCompat
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.ui.Modifier
import androidx.lifecycle.viewmodel.compose.viewModel
import com.messerp.app.data.Notifier
import com.messerp.app.ui.AccessDeniedScreen
import com.messerp.app.ui.MaintenanceScreen
import com.messerp.app.ui.UpdateRequiredScreen
import com.messerp.app.ui.AppViewModel
import com.messerp.app.ui.NotificationsScreen
import com.messerp.app.ui.AuditScreen
import com.messerp.app.ui.BillsScreen
import com.messerp.app.ui.ChangePasswordScreen
import com.messerp.app.ui.CashBookScreen
import com.messerp.app.ui.ChatListScreen
import com.messerp.app.ui.ChatScreen
import com.messerp.app.ui.DepartureScreen
import com.messerp.app.ui.DueScreen
import com.messerp.app.ui.DutyAutoRotationScreen
import com.messerp.app.ui.DutyScreen
import com.messerp.app.ui.FinesScreen
import com.messerp.app.ui.ReportScreen
import com.messerp.app.ui.RiceScreen
import com.messerp.app.ui.RotationScreen
import com.messerp.app.ui.TransparencyScreen
import com.messerp.app.ui.ExpensesScreen
import com.messerp.app.ui.FeedbackScreen
import com.messerp.app.ui.FinanceScreen
import com.messerp.app.ui.HomeScreen
import com.messerp.app.ui.LocalLanguage
import com.messerp.app.ui.LoginScreen
import com.messerp.app.ui.LeaderboardScreen
import com.messerp.app.ui.ManagersScreen
import com.messerp.app.ui.MonthCloseScreen
import com.messerp.app.ui.MealScreen
import com.messerp.app.ui.MessTheme
import com.messerp.app.ui.ContactsAskDialog
import com.messerp.app.ui.ContactsGateScreen
import com.messerp.app.ui.BloodScreen
import com.messerp.app.ui.MemberContactsScreen
import com.messerp.app.ui.PendingApprovalScreen
import com.messerp.app.ui.SosListenScreen
import com.messerp.app.ui.SosScreen
import com.messerp.app.ui.ProfileCardScreen
import com.messerp.app.ui.ProfileCompleteScreen
import com.messerp.app.ui.ProfileScreen
import com.messerp.app.ui.RegisterScreen
import com.messerp.app.ui.Screen
import com.messerp.app.ui.SplashScreen

class MainActivity : ComponentActivity() {
    private val notifPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }
    private var contactsResult: ((Boolean) -> Unit)? = null
    private val contactsPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        contactsResult?.invoke(granted)
    }
    private var micResult: ((Boolean) -> Unit)? = null
    private val micPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        micResult?.invoke(granted)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Notifier.ensureChannels(this)
        setContent {
            val vm: AppViewModel = viewModel()
            LaunchedEffect(Unit) {
                contactsResult = { granted -> vm.onContactsPermissionResult(granted) }
                vm.contactsPermissionLauncher = { contactsPermission.launch(Manifest.permission.READ_CONTACTS) }
                vm.contactsRationaleProvider = {
                    androidx.core.app.ActivityCompat.shouldShowRequestPermissionRationale(this@MainActivity, Manifest.permission.READ_CONTACTS)
                }
                micResult = { granted -> vm.onMicPermissionResult(granted) }
                vm.micPermissionLauncher = { micPermission.launch(Manifest.permission.RECORD_AUDIO) }
            }
            LaunchedEffect(vm.profile?.id) {
                if (vm.profile != null && Build.VERSION.SDK_INT >= 33 &&
                    ContextCompat.checkSelfPermission(this@MainActivity, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    notifPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
                }
            }
            MessTheme(vm.themeMode) {
            CompositionLocalProvider(LocalLanguage provides vm.language) {
                Surface(modifier = Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    val publicScreens = setOf(Screen.Splash, Screen.Login, Screen.Register)
                    if (vm.needsPasswordChange && vm.screen !in publicScreens) {
                        ChangePasswordScreen(vm, forced = true)
                    } else when (vm.screen) {
                        Screen.Splash -> SplashScreen(vm)
                        Screen.Login -> LoginScreen(vm)
                        Screen.Register -> {
                            BackHandler { vm.go(Screen.Login) }
                            RegisterScreen(vm)
                        }
                        Screen.AccessDenied -> AccessDeniedScreen(vm)
                        Screen.Maintenance -> MaintenanceScreen(vm)
                        Screen.UpdateRequired -> UpdateRequiredScreen(vm)
                        Screen.Home -> {
                            HomeScreen(vm)
                            ContactsAskDialog(vm)
                        }
                        Screen.Meal -> {
                            BackHandler { vm.go(Screen.Home) }
                            MealScreen(vm)
                        }
                        Screen.Notifications -> {
                            BackHandler { vm.go(Screen.Home) }
                            NotificationsScreen(vm)
                        }
                        Screen.TransparencyPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            TransparencyScreen(vm)
                        }
                        Screen.LeaderboardPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            LeaderboardScreen(vm)
                        }
                        Screen.DeparturePage -> {
                            BackHandler { vm.go(Screen.Home) }
                            DepartureScreen(vm)
                        }
                        Screen.MonthClosePage -> {
                            BackHandler { vm.go(Screen.Home) }
                            MonthCloseScreen(vm)
                        }
                        Screen.ReportPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            ReportScreen(vm)
                        }
                        Screen.FeedbackPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            FeedbackScreen(vm)
                        }
                        Screen.AuditPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            AuditScreen(vm)
                        }
                        Screen.ChangePasswordPage -> {
                            BackHandler { vm.go(Screen.ProfileScreen) }
                            ChangePasswordScreen(vm, forced = false)
                        }
                        Screen.ChatListPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            ChatListScreen(vm)
                        }
                        Screen.ChatPage -> {
                            BackHandler { vm.openChatList() }
                            ChatScreen(vm)
                        }
                        Screen.RicePage -> {
                            BackHandler { vm.go(Screen.Home) }
                            RiceScreen(vm)
                        }
                        Screen.FinesPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            FinesScreen(vm)
                        }
                        Screen.DutyPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            DutyScreen(vm)
                        }
                        Screen.DutyAutoRotationPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            DutyAutoRotationScreen(vm)
                        }
                        Screen.RotationPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            RotationScreen(vm)
                        }
                        Screen.DuePage -> {
                            BackHandler { vm.go(Screen.Home) }
                            DueScreen(vm)
                        }
                        Screen.CashBookPage -> {
                            BackHandler { vm.go(Screen.TransparencyPage) }
                            CashBookScreen(vm)
                        }
                        Screen.Managers -> {
                            BackHandler { vm.go(Screen.Home) }
                            ManagersScreen(vm)
                        }
                        Screen.Bills -> {
                            BackHandler { vm.go(Screen.Home) }
                            BillsScreen(vm)
                        }
                        Screen.Finance -> {
                            BackHandler { vm.go(Screen.Home) }
                            FinanceScreen(vm)
                        }
                        Screen.Expenses -> {
                            BackHandler { vm.go(Screen.Home) }
                            ExpensesScreen(vm)
                        }
                        Screen.ProfileScreen -> {
                            BackHandler { vm.go(Screen.Home) }
                            ProfileScreen(vm)
                        }
                        Screen.ProfileCompletePage -> {
                            BackHandler { if (!vm.gateLocked) vm.go(Screen.Home) }
                            ProfileCompleteScreen(vm)
                        }
                        Screen.ProfileCardPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            ProfileCardScreen(vm)
                        }
                        Screen.ContactsPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            MemberContactsScreen(vm)
                        }
                        Screen.ContactsGatePage -> {
                            BackHandler { }
                            ContactsGateScreen(vm)
                        }
                        Screen.BloodPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            BloodScreen(vm)
                        }
                        Screen.PendingApprovalPage -> {
                            BackHandler { }
                            PendingApprovalScreen(vm)
                        }
                        Screen.SosPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            SosScreen(vm)
                        }
                        Screen.SosListenPage -> {
                            BackHandler { vm.go(Screen.Home) }
                            SosListenScreen(vm)
                        }
                    }
                }
            }
            }
        }
    }
}
