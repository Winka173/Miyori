package com.apps.winka.miyori

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.appcompat.widget.SwitchCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

internal fun widgetInstances(context: Context) =
    context.getSharedPreferences("miyori_widget_instances", Context.MODE_PRIVATE)

class WidgetConfigureActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        setResult(RESULT_CANCELED, result)
        val manager = AppWidgetManager.getInstance(this)
        val component = if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) null
            else manager.getAppWidgetInfo(widgetId)?.provider
        val provider = MiyoriWidget.providers.firstOrNull { it.javaClass.name == component?.className }
        if (component?.packageName != packageName || provider == null) {
            finish()
            return
        }

        val settings = widgetInstances(this)
        fun dp(amount: Int) = (amount * resources.displayMetrics.density + .5f).toInt()
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), dp(24), dp(24), dp(24))
        }
        fun paragraph(resource: Int, size: Float) = TextView(this).apply {
            setText(resource)
            textSize = size
            setPadding(0, dp(6), 0, dp(12))
        }
        val title = paragraph(R.string.widget_customize, 25f)
        ViewCompat.setAccessibilityHeading(title, true)
        content.addView(title)
        content.addView(paragraph(R.string.widget_customize_summary, 15f))
        val keepPrivate = SwitchCompat(this).apply {
            id = View.generateViewId()
            setText(R.string.widget_keep_private)
            minHeight = dp(56)
            isChecked = savedInstanceState?.getBoolean("private") ?: settings.getBoolean("private/$widgetId", false)
        }
        val compact = SwitchCompat(this).apply {
            id = View.generateViewId()
            setText(R.string.widget_keep_compact)
            minHeight = dp(56)
            isChecked = savedInstanceState?.getBoolean("compact") ?: settings.getBoolean("compact/$widgetId", false)
        }
        content.addView(keepPrivate)
        content.addView(compact)
        content.addView(Button(this).apply {
            setText(R.string.widget_save)
            setOnClickListener {
                settings.edit()
                    .putBoolean("private/$widgetId", keepPrivate.isChecked)
                    .putBoolean("compact/$widgetId", compact.isChecked)
                    .apply()
                provider.onUpdate(this@WidgetConfigureActivity, manager, intArrayOf(widgetId))
                setResult(RESULT_OK, result)
                finish()
            }
        })
        val scroll = ScrollView(this)
        scroll.addView(content)
        ViewCompat.setOnApplyWindowInsetsListener(scroll) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        setContentView(scroll)
        ViewCompat.requestApplyInsets(scroll)
        saveDraft = { state ->
            state.putBoolean("private", keepPrivate.isChecked)
            state.putBoolean("compact", compact.isChecked)
        }
    }

    private var saveDraft: ((Bundle) -> Unit)? = null

    override fun onSaveInstanceState(outState: Bundle) {
        saveDraft?.invoke(outState)
        super.onSaveInstanceState(outState)
    }
}
