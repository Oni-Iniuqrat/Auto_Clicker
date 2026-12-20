package io.github.oniiniuqrat.autoclicker

import android.accessibilityservice.AccessibilityService
import android.app.UiAutomation
import android.graphics.Bitmap
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.oniiniuqrat.autoclicker.core.EnginePlan
import io.github.oniiniuqrat.autoclicker.core.Point
import org.junit.Assert.assertNotNull
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream

/**
 * Genera las capturas de la ficha F-Droid (fastlane/metadata/android/en-US/images/phoneScreenshots) en el emulador.
 * Cada PNG se guarda en /data/local/tmp/acshots; la CI lo descarga y lo imprime en base64 en su registro.
 */
@RunWith(AndroidJUnit4::class)
class ScreenshotTest {
    private val ins = InstrumentationRegistry.getInstrumentation()
    private val ua: UiAutomation by lazy { ins.getUiAutomation(UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES) }

    private fun shell(cmd: String) {
        android.os.ParcelFileDescriptor.AutoCloseInputStream(ua.executeShellCommand(cmd)).use { it.readBytes() }
    }

    /** Guarda la captura en /data/local/tmp/acshots (sobrevive a la desinstalación); la CI la descarga con adb pull. */
    private fun shot(name: String) {
        Thread.sleep(1200)
        val bmp = ua.takeScreenshot() ?: return
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        shell("mkdir -p /data/local/tmp/acshots")
        val io = ua.executeShellCommandRw("dd of=/data/local/tmp/acshots/$name.png")
        android.os.ParcelFileDescriptor.AutoCloseOutputStream(io[1]).use { it.write(out.toByteArray()) }
        android.os.ParcelFileDescriptor.AutoCloseInputStream(io[0]).use { it.readBytes() }
        Log.i("ACSHOT", "$name: ${out.size()} bytes")
    }

    private fun find(v: View, text: String): View? {
        if (v is TextView && v.text.contains(text)) return v
        if (v is ViewGroup) for (i in 0 until v.childCount) find(v.getChildAt(i), text)?.let { return it }
        return null
    }

    @Test fun captureStoreScreenshots() {
        val pkg = "io.github.oniiniuqrat.autoclicker"
        shell("settings put secure accessibility_enabled 1")
        shell("settings put secure enabled_accessibility_services $pkg/$pkg.ClickService")
        var waited = 0
        while (ClickService.instance == null && waited < 20_000) { Thread.sleep(250); waited += 250 }
        val svc = ClickService.instance
        assertNotNull("El servicio de accesibilidad no se conectó", svc)
        val (w, h) = svc!!.screenSize().let { it.x to it.y }

        // Perfil de demostración con toques y un deslizamiento
        val st = Repo.store(ins.targetContext)
        val name = "Demo"
        val p = if (st.exists(name)) st.load(name) else st.create(name)
        p.points.clear()
        p.points += Point("Accept button", w / 2, h * 6 / 10)
        p.points += Point("Scroll list", w / 2, h * 3 / 4, action = "Swipe", endX = w / 2, endY = h / 4, swipeMs = 350)
        p.points += Point("Next tab", w / 4, h / 8, delayMs = 1500)
        p.renumber()
        p.intervalMs = 4000; p.maxCycles = 50
        st.save(p)
        st.settings.activeProfile = name; st.settings.helpShown = true; st.saveSettings()

        ActivityScenario.launch(MainActivity::class.java).use { sc ->
            shot("1_main")
            sc.onActivity { a -> find(a.window.decorView, "Scroll list")?.performClick() }
            shot("2_swipe_editor")
            ua.performGlobalAction(AccessibilityService.GLOBAL_ACTION_BACK)
            Thread.sleep(500)
        }
        ua.performGlobalAction(AccessibilityService.GLOBAL_ACTION_HOME)
        Thread.sleep(800)
        svc.engine.start(EnginePlan.from(p, 1_000_000, dryRun = true))
        svc.showPanelForTest()
        svc.expandPanelForTest()
        shot("3_floating_menu")
        svc.engine.stop("capturas")
        svc.engine.join(5000)
        Thread.sleep(500)
        svc.main.post { svc.startMacro { } }
        shot("4_macro_recording")
        svc.finishMacroForTest()
        Thread.sleep(500)
    }
}
