package com.messerp.app.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.BuildConfig

@Composable
fun Field(
    label: String,
    value: String,
    onChange: (String) -> Unit,
    keyboard: KeyboardType = KeyboardType.Text,
    password: Boolean = false,
    hint: String = "",
    singleLine: Boolean = true
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        OutlinedTextField(
            value = value,
            onValueChange = onChange,
            placeholder = { if (hint.isNotEmpty()) Text(hint) },
            singleLine = singleLine,
            minLines = if (singleLine) 1 else 3,
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth(),
            keyboardOptions = KeyboardOptions(keyboardType = if (password) KeyboardType.Password else keyboard),
            visualTransformation = if (password) PasswordVisualTransformation() else VisualTransformation.None
        )
    }
}

@Composable
fun MessageText(vm: AppViewModel) {
    val m = vm.message ?: return
    Text(
        m,
        color = if (vm.messageIsError) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary
    )
}

@Composable
fun PrimaryButton(text: String, enabled: Boolean, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        enabled = enabled,
        shape = RoundedCornerShape(12.dp),
        modifier = Modifier.fillMaxWidth().height(52.dp)
    ) { Text(text, fontSize = 16.sp, fontWeight = FontWeight.Bold) }
}

@Composable
fun SecondaryButton(text: String, onClick: () -> Unit) {
    OutlinedButton(
        onClick = onClick,
        shape = RoundedCornerShape(12.dp),
        modifier = Modifier.fillMaxWidth().height(48.dp)
    ) { Text(text, fontWeight = FontWeight.SemiBold) }
}

@Composable
fun AuthColumn(content: @Composable () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp, vertical = 32.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        content()
    }
}

@Composable
fun SplashScreen(vm: AppViewModel) {
    Column(
        modifier = Modifier.fillMaxSize().padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        LogoMark(72.dp)
        Spacer(Modifier.height(24.dp))
        if (vm.busy) {
            CircularProgressIndicator()
        } else {
            MessageText(vm)
            Spacer(Modifier.height(12.dp))
            Button(onClick = { vm.restore() }, shape = RoundedCornerShape(12.dp)) { Text(tr("আবার চেষ্টা করুন", "Try again")) }
        }
    }
}

@Composable
fun LoginScreen(vm: AppViewModel, adminMode: Boolean) {
    var phone by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var taps by remember { mutableIntStateOf(0) }

    AuthColumn {
        Spacer(Modifier.height(24.dp))
        LogoMark()
        Text(
            if (vm.mainAdminApp) tr("মূল অ্যাডমিন লগইন", "Main admin login") else if (adminMode) tr("অ্যাডমিন লগইন", "Admin login") else tr("স্মার্ট ট্রান্সপারেন্ট\nমেস", "Smart Transparent\nMess"),
            fontSize = 26.sp,
            fontWeight = FontWeight.Bold,
            lineHeight = 32.sp
        )
        Text(
            if (adminMode) tr("সার্ভার আপনার রোল যাচাই করবে।", "The server will verify your role.") else tr("স্বচ্ছ হিসাব, সবার জন্য", "Transparent accounts, for everyone"),
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        if (!vm.configured) {
            Text(tr("ব্যাকএন্ড কনফিগার করা নেই (SUPABASE_URL ও SUPABASE_ANON_KEY প্রয়োজন)।", "The backend isn't configured (SUPABASE_URL and SUPABASE_ANON_KEY are required)."), color = MaterialTheme.colorScheme.error)
        }
        Spacer(Modifier.height(8.dp))
        Field(tr("ফোন নম্বর", "Phone number"), phone, { phone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field(tr("পাসওয়ার্ড", "Password"), password, { password = it }, password = true, hint = "••••••••")
        MessageText(vm)
        PrimaryButton(
            text = if (vm.busy) tr("অপেক্ষা করুন...", "Please wait...") else if (adminMode) tr("অ্যাডমিন হিসেবে প্রবেশ", "Sign in as admin") else tr("লগইন", "Log in"),
            enabled = !vm.busy,
            onClick = { vm.login(phone, password, adminMode) }
        )
        if (adminMode) {
            SecondaryButton(tr("সাধারণ লগইনে ফিরুন", "Back to regular login")) { vm.go(Screen.Login) }
        } else {
            Text(
                tr("পাসওয়ার্ড ভুলে গেলে অ্যাডমিনকে বলুন, তিনি সাহায্য করবেন।", "If you forget your password, tell an admin — they can help."),
                fontSize = 13.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.fillMaxWidth()
            )
            if (!vm.mainAdminApp) {
                SecondaryButton(tr("ইনভাইট কোড দিয়ে যোগ দিন", "Join with an invite code")) { vm.go(Screen.Register) }
            }
            Text(
                tr("অ্যাপ সংস্করণ ${BuildConfig.VERSION_NAME}", "App version ${BuildConfig.VERSION_NAME}"),
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 24.dp)
                    .clickable {
                        taps++
                        if (taps >= 7 && !vm.mainAdminApp) {
                            taps = 0
                            vm.go(Screen.AdminLogin)
                        }
                    }
            )
        }
    }
}

@Composable
fun RegisterScreen(vm: AppViewModel) {
    var name by rememberSaveable { mutableStateOf("") }
    var phone by rememberSaveable { mutableStateOf("") }
    var fatherName by rememberSaveable { mutableStateOf("") }
    var fatherPhone by rememberSaveable { mutableStateOf("") }
    var motherName by rememberSaveable { mutableStateOf("") }
    var motherPhone by rememberSaveable { mutableStateOf("") }
    var room by rememberSaveable { mutableStateOf("") }
    var seat by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var confirm by rememberSaveable { mutableStateOf("") }
    var invite by rememberSaveable { mutableStateOf("") }

    AuthColumn {
        LogoMark(48.dp)
        Text(tr("নতুন অ্যাকাউন্ট", "New account"), fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Text(tr("অ্যাডমিনের দেওয়া ইনভাইট কোড লাগবে।", "You'll need an invite code from an admin."), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Field(tr("পুরো নাম", "Full name"), name, { name = it })
        Field(tr("ফোন নম্বর", "Phone number"), phone, { phone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field(tr("রুম নম্বর", "Room number"), room, { room = it })
        Field(tr("সিট নম্বর", "Seat number"), seat, { seat = it })
        Text(tr("অভিভাবকের তথ্য", "Guardian details"), fontSize = 16.sp, fontWeight = FontWeight.Bold)
        Text(
            tr(
                "বাবা বা মা, কমপক্ষে একজনের নাম ও ফোন নম্বর দিতে হবে। চাইলে দুজনেরই দিতে পারেন। দিতে না চাইলে মূল অ্যাডমিনের সঙ্গে যোগাযোগ করুন, তিনি বিশেষ কোড দেবেন।",
                "You must give the name and phone number of at least one parent. You may give both. If you'd rather not, contact the main admin — they can give you a special code."
            ),
            fontSize = 13.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Field(tr("বাবার নাম", "Father's name"), fatherName, { fatherName = it })
        Field(tr("বাবার ফোন নম্বর", "Father's phone number"), fatherPhone, { fatherPhone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field(tr("মায়ের নাম", "Mother's name"), motherName, { motherName = it })
        Field(tr("মায়ের ফোন নম্বর", "Mother's phone number"), motherPhone, { motherPhone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field(tr("পাসওয়ার্ড (কমপক্ষে ৮ অক্ষর)", "Password (at least 8 characters)"), password, { password = it }, password = true)
        Field(tr("পাসওয়ার্ড আবার দিন", "Re-enter password"), confirm, { confirm = it }, password = true)
        Field(tr("ইনভাইট কোড", "Invite code"), invite, { invite = it })
        MessageText(vm)
        PrimaryButton(
            text = if (vm.busy) tr("অপেক্ষা করুন...", "Please wait...") else tr("রেজিস্ট্রেশন", "Register"),
            enabled = !vm.busy,
            onClick = {
                vm.register(
                    name, phone, fatherName, fatherPhone, motherName, motherPhone,
                    room, seat, password, confirm, invite
                )
            }
        )
        SecondaryButton(tr("লগইনে ফিরুন", "Back to login")) { vm.go(Screen.Login) }
    }
}
