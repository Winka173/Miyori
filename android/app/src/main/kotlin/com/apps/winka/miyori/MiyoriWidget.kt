package com.apps.winka.miyori

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.net.Uri
import android.graphics.Bitmap
import android.os.Bundle
import android.os.Looper
import android.os.Handler
import android.graphics.Typeface
import android.os.Build
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.util.Base64
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject

/** Widget Studio, where widget data is turned on. */
private const val TURN_ON = "miyori://open/v1/widgets"
private const val ACTION_HUG = "com.apps.winka.miyori.WIDGET_HUG"

abstract class MiyoriWidget(
    val section: String,
    private val heading: Int,
    private val fallback: String,
) : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        if (appWidgetIds.isNotEmpty()) WidgetClock.schedule(context)
        val raw = context.getSharedPreferences("miyori_widget", Context.MODE_PRIVATE)
            .getString("snapshot", "{}").orEmpty()
        val snapshot = runCatching { JSONObject(raw) }.getOrDefault(JSONObject())
        val today = LocalDate.now()
        val language = snapshot.optString("language")
        val display = if (language == "en" || language == "vi") {
            context.createConfigurationContext(Configuration(context.resources.configuration).apply {
                setLocale(Locale.forLanguageTag(language))
            })
        } else context
        val stored = if (snapshot.optInt("version") == 1) snapshot.optJSONObject(section) else null
        val published = if (section == "memories" && stored != null) memoryForDay(stored, today) else stored
        val settings = widgetInstances(context)
        val publicPicture by lazy { decodePicture(published) }
        val home = "miyori://open/v1/$fallback"
        val filtered by lazy { published?.let { redacted(it, today) } }
        // Optional Widget Studio style (design tokens only). Without it every
        // widget keeps its original layout and colours.
        val style = stored?.optJSONObject("style")
        val stylePicture by lazy {
            when (style?.optString("photo")) {
                "none" -> null
                "avatar" -> decodePicture(if (snapshot.optInt("version") == 1) snapshot.optJSONObject("avatar") else null)
                "memory" -> decodePicture((if (snapshot.optInt("version") == 1) snapshot.optJSONObject("memories") else null)
                    ?.let { memoryForDay(it, today) })
                else -> publicPicture
            }
        }
        for (id in appWidgetIds) {
            val privateMode = settings.getBoolean("private/$id", false) || style?.optBoolean("private") == true
            val row = if (privateMode) filtered else published
            val events = if (section == "calendar" && row != null) calendarRows(row, today) else emptyList()
            // Without a snapshot the person has not turned widget data on yet.
            val value = if (row == null) display.getString(
                if (snapshot.optInt("version") == 1) R.string.widget_open else R.string.widget_turn_on)
                else render(display, snapshot, row, today, events)
            val route = (if (section == "calendar") events.firstOrNull() else row)
                ?.optString("link")?.ifBlank { null }
                // "Turn on widget data" opens the page that has the button.
                ?: if (snapshot.optInt("version") == 1) home else TURN_ON
            val chosen = if (privateMode) null else if (style != null) stylePicture else publicPicture
            // Tapped a moment ago: the two hug for a couple of seconds.
            val hugging = section == "avatar" && chosen != null &&
                settings.getLong("hug/$id", 0) > System.currentTimeMillis()
            val picture = if (hugging) decodeHug(published) ?: chosen else chosen
            val options = manager.getAppWidgetOptions(id)
            val expanded = !settings.getBoolean("compact/$id", false) &&
                style?.optBoolean("compact") != true &&
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) >= 146 &&
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= 180
            val centered = style?.optString("layout") == "centered"
            fun build(width: Int, height: Int): RemoteViews {
                val root = RemoteViews(context.packageName, when {
                    style == null -> if (expanded) R.layout.widget_expanded else R.layout.together_widget
                    centered -> if (expanded) R.layout.widget_centered_expanded else R.layout.widget_centered
                    else -> if (expanded) R.layout.widget_styled_expanded else R.layout.widget_styled
                })
                val padding = if (style != null) applyStyle(root, style, expanded)
                    else Padding(14, 14, 14, 14)
                val lines = mutableListOf<Line>()
                root.setTextViewText(R.id.widget_heading, display.getString(heading))
                root.setTextViewText(R.id.widget_days, value)
                root.setViewVisibility(R.id.widget_picture, if (picture == null) View.GONE else View.VISIBLE)
                if (picture != null) root.setImageViewBitmap(R.id.widget_picture, picture)
                root.setOnClickPendingIntent(R.id.widget_root, open(context, id * 4,
                    if (expanded && section == "calendar" && row != null) home else route))
                if (expanded) {
                    root.setOnClickPendingIntent(R.id.widget_days, open(context, id * 4 + 1, route))
                    val details = if (row == null) emptyList() else details(display, snapshot, row, today, events)
                    for ((index, view) in listOf(R.id.widget_secondary, R.id.widget_tertiary).withIndex()) {
                        val detail = details.getOrNull(index)
                        root.setViewVisibility(view, if (detail == null) View.GONE else View.VISIBLE)
                        if (detail != null) {
                            root.setTextViewText(view, detail.first)
                            lines.add(Line(view, 14f, detail.first, maxLines = 2,
                                above = if (index == 0) 5 else 3, inside = 8, optional = true))
                            root.setOnClickPendingIntent(view, open(context, id * 4 + index + 2, detail.second ?: route))
                        }
                    }
                } else {
                    val open = display.getString(R.string.widget_open)
                    root.setTextViewText(R.id.widget_ping, open)
                    root.setViewVisibility(R.id.widget_ping, if (value == open) View.INVISIBLE else View.VISIBLE)
                    if (value != open && section != "ping") {
                        lines.add(Line(R.id.widget_ping, 14f, open, optional = true))
                    }
                }
                if (section == "avatar" && picture != null && !privateMode) {
                    // A tap on the couple makes them hug right on the widget.
                    root.setOnClickPendingIntent(R.id.widget_picture, hugIntent(context, id))
                }
                if (section == "ping") {
                    // One tap on the heart sends a heartbeat: the app opens straight
                    // into sending it, with no screen to pass first.
                    val beat = open(context, id * 4 + 3, "miyori://ping/heartbeat")
                    val line = if (expanded) R.id.widget_tertiary else R.id.widget_ping
                    root.setViewVisibility(line, View.VISIBLE)
                    root.setTextViewText(line, display.getString(R.string.widget_heartbeat))
                    root.setOnClickPendingIntent(line, beat)
                    lines.add(Line(line, 14f, display.getString(R.string.widget_heartbeat),
                        above = if (expanded) 3 else 0, inside = if (expanded) 8 else 0))
                }
                fit(context, root, FitBox(width, height, padding), lines,
                    Line(R.id.widget_heading, when {
                        expanded || centered -> 13f
                        style == null -> 16f
                        else -> 15f
                    }, display.getString(heading), bold = true,
                        maxLines = if (expanded || style == null) 2 else 1, own = true),
                    Line(R.id.widget_days, when {
                        style == null -> if (expanded) 20f else 19f
                        centered -> if (expanded) 23f else 20f
                        else -> if (expanded) 21f else 19f
                    }, value, bold = true, maxLines = 2,
                        above = if (centered) 0 else if (expanded) 5 else if (style != null) 4 else 0,
                        minHeight = when {
                            expanded -> 0
                            style == null -> 36
                            centered -> 30
                            else -> 34
                        }, own = row?.optString("text").isNullOrBlank()),
                    picture = if (picture == null) null else when {
                        expanded -> (if (centered) 84 else 78) to 70
                        centered -> 40 to 36
                        else -> (if (style == null) 50 else 48) to 46
                    }, stacked = centered, scale = when (style?.optString("size")) {
                        "small" -> .86f
                        "large" -> 1.16f
                        else -> 1f
                    }, root = if (style == null) R.id.widget_root else R.id.widget_content)
                return root
            }
            // Portrait is min width by max height, landscape the other way.
            fun size(key: String, other: Int) = options.getInt(key).takeIf { it > 0 } ?: other
            val narrow = size(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 160)
            val wide = size(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, narrow)
            val low = size(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 104)
            val tall = size(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, low)
            val portrait = build(narrow, tall)
            manager.updateAppWidget(id, if (narrow == wide && low == tall) portrait
                else RemoteViews(build(wide, low), portrait))
        }
    }

    private class Padding(val start: Int, val top: Int, val end: Int, val bottom: Int)
    private class FitBox(val width: Int, val height: Int, val padding: Padding)

    /** One text of a widget. Sizes are in dp, [size] in sp. */
    private class Line(val view: Int, val size: Float, val text: String,
                       val bold: Boolean = false, val maxLines: Int = 1,
                       val above: Int = 0, val inside: Int = 0, val minHeight: Int = 0,
                       val optional: Boolean = false, val own: Boolean = false)

    /**
     * Sizes the texts so none is cut on a small widget with a large font size.
     * What fits at the chosen font size keeps it. Otherwise the margins tighten
     * first, then the texts shrink a little, then the "Open Miyori" hint (the
     * whole card opens Miyori anyway) or the last detail makes room.
     */
    private fun fit(context: Context, target: RemoteViews, box: FitBox, extra: List<Line>,
                    heading: Line, value: Line, picture: Pair<Int, Int>?, stacked: Boolean,
                    scale: Float, root: Int) {
        val metrics = context.resources.displayMetrics
        val density = metrics.density
        fun natural(line: Line) =
            TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, line.size * scale, metrics) / density
        val enlarged = natural(value) / (value.size * scale)
        val inner = box.width - box.padding.start - box.padding.end

        /** Height in dp, or null when one of our own texts would lose its end. */
        fun measure(line: Line, shrink: Float, width: Int): Float? {
            val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
                textSize = natural(line) * shrink * density
                typeface = if (line.bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            }
            val layout = StaticLayout.Builder
                .obtain(line.text, 0, line.text.length, paint, (width * density).toInt().coerceAtLeast(1))
                .setBreakStrategy(Layout.BREAK_STRATEGY_HIGH_QUALITY)
                .apply { if (Build.VERSION.SDK_INT >= 28) setUseLineSpacingFromFallbacks(true) }
                .build()
            if (line.own && enlarged > 1.05f && layout.lineCount > line.maxLines) return null
            val height = layout.getLineBottom(minOf(line.maxLines, layout.lineCount) - 1) / density
            return maxOf(height + line.inside, line.minHeight.toFloat()) + line.above
        }
        fun fits(shown: List<Line>, shrink: Float, vertical: Int): Boolean {
            val beside = if (picture != null && !stacked) picture.first else 0
            var used = vertical.toFloat()
            used += measure(heading, shrink, inner) ?: return false
            val main = measure(value, shrink, inner - beside) ?: return false
            used += if (picture == null) main
                else if (stacked) main + picture.second else maxOf(main, picture.second.toFloat())
            for (line in shown) used += measure(line, shrink, inner) ?: return false
            return used <= box.height
        }
        fun tight(value: Int) = if (value == 14) 8 else value
        val roomy = box.padding.top + box.padding.bottom
        val snug = tight(box.padding.top) + tight(box.padding.bottom)
        val steps = generateSequence(1f) { it - .04f }
        // Large type stays clearly larger; normal type may give way a little.
        val comfortable = if (enlarged > 1.1f) 1.2f else .84f
        val optional = extra.count { it.optional }
        var shown = extra
        var shrink = .75f / enlarged
        var vertical = snug
        search@ for (dropped in 0..optional) {
            val kept = extra.filterNot { it in extra.filter(Line::optional).takeLast(dropped) }
            val floor = if (dropped == optional) .75f else comfortable
            shown = kept
            for (step in steps.takeWhile { it * enlarged >= floor }) {
                for (padding in listOf(roomy, snug)) {
                    if (fits(kept, step, padding)) {
                        shrink = step
                        vertical = padding
                        break@search
                    }
                }
            }
        }
        for (line in listOf(heading, value) + extra) {
            target.setTextViewTextSize(line.view, TypedValue.COMPLEX_UNIT_DIP, natural(line) * shrink)
        }
        for (line in extra - shown.toSet()) target.setViewVisibility(line.view, View.GONE)
        fun px(dp: Int) = (dp * density + .5f).toInt()
        val top = px(if (vertical == snug) tight(box.padding.top) else box.padding.top)
        val bottom = px(if (vertical == snug) tight(box.padding.bottom) else box.padding.bottom)
        val rtl = context.resources.configuration.layoutDirection == View.LAYOUT_DIRECTION_RTL
        target.setViewPadding(root,
            px(if (rtl) box.padding.end else box.padding.start), top,
            px(if (rtl) box.padding.start else box.padding.end), bottom)
    }

    private fun hugIntent(context: Context, id: Int): PendingIntent {
        val intent = Intent(context, javaClass).apply {
            action = ACTION_HUG
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            data = Uri.parse("miyori-widget://hug/$id")
        }
        return PendingIntent.getBroadcast(context, id * 4 + 3, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_HUG) {
            super.onReceive(context, intent)
            return
        }
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return
        val manager = AppWidgetManager.getInstance(context)
        val settings = widgetInstances(context)
        settings.edit().putLong("hug/$id", System.currentTimeMillis() + 2500).apply()
        onUpdate(context, manager, intArrayOf(id))
        // Back to the chosen pose after a moment.
        val pending = goAsync()
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                settings.edit().remove("hug/$id").apply()
                onUpdate(context, manager, intArrayOf(id))
            } finally {
                pending.finish()
            }
        }, 2600)
    }

    private fun decodeHug(row: JSONObject?): Bitmap? =
        row?.optString("pictureHug")?.takeIf { it.isNotEmpty() && it.length <= 140_000 }
            ?.let { encoded -> runCatching {
                val data = Base64.decode(encoded, Base64.DEFAULT)
                BitmapFactory.decodeByteArray(data, 0, data.size)
            }.getOrNull() }

    private fun decodePicture(row: JSONObject?): Bitmap? =
        row?.optString("picture")?.takeIf { it.isNotEmpty() && it.length <= 140_000 }
            ?.let { encoded -> runCatching {
                val data = Base64.decode(encoded, Base64.DEFAULT)
                BitmapFactory.decodeByteArray(data, 0, data.size)
            }.getOrNull() }

    /** Colours of one Studio palette; mirrors widgetPaletteColors in Dart. */
    private class Palette(val background: Int, val heading: Int, val primary: Int, val secondary: Int)

    /**
     * Applies the Studio style tokens to a styled layout. Only views present
     * in both the compact and expanded variants, plus the variant's own detail
     * views, are touched, so RemoteViews never targets a missing view. Returns
     * the padding that keeps text off the art and the sticker; [fit] sets it
     * together with the text sizes.
     */
    private fun applyStyle(root: RemoteViews, style: JSONObject, expanded: Boolean): Padding {
        val details = if (expanded) listOf(R.id.widget_secondary, R.id.widget_tertiary)
            else listOf(R.id.widget_ping)
        palettes[style.optString("palette")]?.let { palette ->
            root.setInt(R.id.widget_root, "setBackgroundResource", palette.background)
            root.setTextColor(R.id.widget_heading, palette.heading)
            root.setTextColor(R.id.widget_days, palette.primary)
            for (view in details) root.setTextColor(view, palette.secondary)
        }
        val art = style.optString("art")
        root.setViewVisibility(R.id.widget_art_clouds, if (art == "clouds") View.VISIBLE else View.GONE)
        root.setViewVisibility(R.id.widget_art_hill, if (art == "hill") View.VISIBLE else View.GONE)
        val sticker = stickers[style.optString("sticker")]
        val corner = style.optString("corner").takeIf { it in corners } ?: "topEnd"
        for ((name, view) in corners) {
            val shown = sticker != null && name == corner
            root.setViewVisibility(view, if (shown) View.VISIBLE else View.GONE)
            if (shown) root.setImageViewResource(view, sticker!!)
        }
        // Keep text off the art and the sticker so every pair stays legible.
        val stickerEnd = sticker != null && corner.endsWith("End")
        val stickerStart = sticker != null && corner.endsWith("Start")
        return Padding(
            start = if (stickerStart) 36 else 14,
            top = if (art == "clouds") 30 else 14,
            end = if (stickerEnd) 36 else 14,
            bottom = if (art == "hill") 34 else 14)
    }

    private fun memoryForDay(row: JSONObject, today: LocalDate): JSONObject {
        val rotation = row.optJSONArray("rotation") ?: return row
        val size = rotation.length()
        if (size !in 1..6) return row
        val days = ChronoUnit.DAYS.between(LocalDate.of(2026, 1, 1), today)
        val current = rotation.optJSONObject(Math.floorMod(days, size.toLong()).toInt()) ?: return row
        return JSONObject(current, arrayOf("text", "picture", "link"))
            .put("count", row.optInt("count"))
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val editor = widgetInstances(context).edit()
        for (id in appWidgetIds) editor.remove("private/$id").remove("compact/$id")
        editor.apply()
        super.onDeleted(context, appWidgetIds)
    }

    private fun redacted(row: JSONObject, today: LocalDate): JSONObject {
        if (section in arrayOf("firsts", "coupon", "couponExpiry")) return JSONObject()
        val copy = JSONObject(row, if (section == "question") arrayOf("date")
            else arrayOf("count", "checked", "start", "date"))
        if (section == "calendar") {
            val events = JSONArray()
            for (event in calendarRows(row, today)) {
                events.put(JSONObject(event, arrayOf("date")))
            }
            copy.put("upcoming", events)
        }
        return copy
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        super.onAppWidgetOptionsChanged(context, manager, id, options)
        onUpdate(context, manager, intArrayOf(id))
    }

    private fun open(context: Context, request: Int, route: String): PendingIntent {
        val target = Intent(Intent.ACTION_VIEW, Uri.parse(route), context, MainActivity::class.java)
        return PendingIntent.getActivity(context, request, target,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun calendarRows(row: JSONObject, today: LocalDate): List<JSONObject> {
        val list = row.optJSONArray("upcoming")
        val rows = if (list == null) listOf(row) else
            (0 until minOf(4, list.length())).mapNotNull(list::optJSONObject)
        return rows.filter { date(it, "date")?.let { day -> !day.isBefore(today) } == true }
    }

    private fun dateLabel(context: Context, day: LocalDate): String = day.format(
        DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
            .withLocale(context.resources.configuration.locales[0])
    )

    private fun eventLabel(context: Context, row: JSONObject): String = listOfNotNull(
        row.optString("text").ifBlank { null },
        date(row, "date")?.let { dateLabel(context, it) },
    ).joinToString(" · ")

    private fun details(context: Context, snapshot: JSONObject, row: JSONObject,
                        today: LocalDate, events: List<JSONObject>): List<Pair<String, String?>> {
        return when (section) {
            "counter" -> {
                val rows = mutableListOf<Pair<String, String?>>()
                date(row, "start")?.let { start ->
                    var next = start.withYear(today.year)
                    if (next.isBefore(today) || next == start) next = start.withYear(today.year + 1)
                    val label = dateLabel(context, next)
                    rows.add(context.getString(R.string.widget_next_anniversary, label) to null)
                }
                distanceLabel(context, row)?.let { rows.add(it to null) }
                rows
            }
            "checkin" -> if (snapshot.optString("day") == today.toString() && row.has("partnerChecked"))
                listOf(context.getString(if (row.optBoolean("partnerChecked"))
                    R.string.widget_partner_checked else R.string.widget_partner_pending) to null)
                else emptyList()
            "calendar" -> events.drop(1).take(2).map { eventLabel(context, it) to it.optString("link").ifBlank { null } }
            "memories" -> if (row.has("text"))
                listOf(context.getString(R.string.widget_memory_count, row.optInt("count")) to null)
                else emptyList()
            "goals" -> if (row.has("text"))
                listOf(context.getString(R.string.widget_goal_count, row.optInt("count")) to null)
                else emptyList()
            "firsts" -> date(row, "date")?.let { listOf(dateLabel(context, it) to null) } ?: emptyList()
            "coupon", "couponExpiry" -> {
                val status = couponStatus(context, row, today) ?: return emptyList()
                val expiry = date(row, "date")
                listOf(status to null) + if (expiry != null) listOf(dateLabel(context, expiry) to null) else emptyList()
            }
            else -> emptyList()
        }
    }

    private fun render(context: Context, snapshot: JSONObject, row: JSONObject, today: LocalDate,
                       events: List<JSONObject>): String {
        val detail = row.optString("text").ifBlank { null }
        val count = row.optInt("count")
        return when (section) {
            "calendarAge" -> {
                val start = date(row, "start") ?: return context.getString(R.string.widget_open)
                val (years, months, days) = calendarAge(start, today)
                context.getString(R.string.widget_calendar_age_value, years, months, days)
            }
            "anniversary" -> {
                val start = date(row, "start") ?: return context.getString(R.string.widget_open)
                val inYear = start.withYear(today.year)
                val next = if (inYear.isBefore(today) || inYear == start) start.withYear(today.year + 1) else inYear
                val days = ChronoUnit.DAYS.between(today, next).toInt()
                if (days == 0) context.getString(R.string.widget_anniversary_today)
                else context.resources.getQuantityString(R.plurals.widget_anniversary_days, days, days)
            }
            "question" -> context.getString(
                if (row.optBoolean("checked") && row.optString("date") == LocalDate.now(ZoneOffset.UTC).toString())
                    R.string.widget_question_answered else R.string.widget_question_open
            )
            "galaxy" -> context.resources.getQuantityString(R.plurals.widget_galaxy_stars, count, count)
            "firsts" -> detail ?: context.getString(R.string.widget_firsts_open)
            "coupon" -> detail ?: context.getString(R.string.widget_coupon_open)
            "couponExpiry" -> {
                if (detail == null) return context.getString(R.string.widget_coupon_open)
                val status = row.optString("status")
                val expiry = date(row, "date")
                if (expiry == null || (status != "available" && status != "requested")) return detail
                val days = ChronoUnit.DAYS.between(today, expiry).toInt()
                when {
                    days < 0 -> context.getString(R.string.widget_coupon_expired)
                    days == 0 -> context.getString(R.string.widget_coupon_today)
                    else -> context.resources.getQuantityString(R.plurals.widget_coupon_days, days, days)
                }
            }
            "counter" -> {
                val start = date(row, "start") ?: return context.getString(R.string.widget_open)
                val days = ChronoUnit.DAYS.between(start, today).toInt().coerceAtLeast(0)
                context.resources.getQuantityString(R.plurals.widget_days, days, days)
            }
            "checkin" -> context.getString(
                if (snapshot.optString("day") == today.toString() && row.optBoolean("checked"))
                    R.string.widget_checkin_done else R.string.widget_checkin_pending
            )
            "calendar" -> events.firstOrNull()?.let { eventLabel(context, it) } ?: context.getString(R.string.widget_no_event)
            "memories" -> detail ?: context.getString(R.string.widget_memory_count, count)
            "goals" -> detail ?: context.getString(R.string.widget_goal_count, count)
            "tree" -> context.getString(R.string.widget_tree_count, count)
            "avatar" -> detail ?: context.getString(R.string.widget_identity)
            "ping" -> context.getString(R.string.widget_compose)
            else -> context.getString(R.string.widget_open)
        }
    }

    /** Partner distance, present only when the person opted in from the app. */
    private fun distanceLabel(context: Context, row: JSONObject): String? {
        val distance = row.optJSONObject("distance") ?: return null
        val unit = distance.optString("unit").takeIf { it == "km" || it == "mi" } ?: return null
        val value = distance.optInt("value", -1)
        return when {
            value < 0 -> null
            value == 0 -> context.getString(R.string.widget_distance_near, unit)
            else -> context.getString(R.string.widget_distance, value, unit)
        }
    }

    private fun date(row: JSONObject, key: String): LocalDate? =
        runCatching { LocalDate.parse(row.optString(key)) }.getOrNull()

    private fun couponStatus(context: Context, row: JSONObject, today: LocalDate): String? {
        val status = row.optString("status")
        val expired = date(row, "date")?.isBefore(today) == true
        val resource = when {
            expired && (status == "available" || status == "requested") -> R.string.widget_coupon_expired
            status == "available" -> R.string.widget_coupon_available
            status == "requested" -> R.string.widget_coupon_requested
            status == "redeemed" -> R.string.widget_coupon_redeemed
            status == "archived" -> R.string.widget_coupon_archived
            else -> return null
        }
        return context.getString(resource)
    }

    private fun calendarAge(start: LocalDate, today: LocalDate): Triple<Int, Int, Int> {
        if (today < start) return Triple(0, 0, 0)
        var years = today.year - start.year
        if (start.withYear(start.year + years) > today) years--
        val anchor = start.withYear(start.year + years)
        fun monthAt(offset: Int): LocalDate {
            val month = YearMonth.from(anchor).plusMonths(offset.toLong())
            return month.atDay(minOf(start.dayOfMonth, month.lengthOfMonth()))
        }
        var months = 0
        while (months < 11 && monthAt(months + 1) <= today) months++
        val last = if (months == 0) anchor else monthAt(months)
        return Triple(years, months, ChronoUnit.DAYS.between(last, today).toInt())
    }

    companion object {
        private val palettes = mapOf(
            "strawberry" to Palette(R.drawable.widget_bg_strawberry, 0xFFA02C4E.toInt(), 0xFF4A2C33.toInt(), 0xFF62323F.toInt()),
            "cherry" to Palette(R.drawable.widget_bg_cherry, 0xFF8E1534.toInt(), 0xFF4A1622.toInt(), 0xFF5F1F2D.toInt()),
            "sunshine" to Palette(R.drawable.widget_bg_sunshine, 0xFF6E4A00.toInt(), 0xFF3F2F05.toInt(), 0xFF54420F.toInt()),
            "grape" to Palette(R.drawable.widget_bg_grape, 0xFF52339A.toInt(), 0xFF2E1F52.toInt(), 0xFF46336E.toInt()),
            "bubble" to Palette(R.drawable.widget_bg_bubble, 0xFF1B5590.toInt(), 0xFF16304D.toInt(), 0xFF2A4A6B.toInt()),
            "matcha" to Palette(R.drawable.widget_bg_matcha, 0xFF2A6125.toInt(), 0xFF22381F.toInt(), 0xFF33502E.toInt()),
            "peach" to Palette(R.drawable.widget_bg_peach, 0xFF8A3727.toInt(), 0xFF4A2418.toInt(), 0xFF66382A.toInt()),
            "midnight" to Palette(R.drawable.widget_bg_midnight, 0xFFFFC94D.toInt(), 0xFFFFF6F3.toInt(), 0xFFE3D7FF.toInt()),
            "paper" to Palette(R.drawable.widget_bg_paper, 0xFF7A5560.toInt(), 0xFF4A2C33.toInt(), 0xFF5E474D.toInt()),
        )
        private val stickers = mapOf(
            "heart" to R.drawable.widget_sticker_heart,
            "star" to R.drawable.widget_sticker_star,
            "sparkle" to R.drawable.widget_sticker_sparkle,
            "cloud" to R.drawable.widget_sticker_cloud,
            "strawberry" to R.drawable.widget_sticker_strawberry,
            "daisy" to R.drawable.widget_sticker_daisy,
        )
        private val corners = linkedMapOf(
            "topStart" to R.id.widget_sticker_top_start,
            "topEnd" to R.id.widget_sticker_top_end,
            "bottomStart" to R.id.widget_sticker_bottom_start,
            "bottomEnd" to R.id.widget_sticker_bottom_end,
        )

        val providers: List<MiyoriWidget> = listOf(
            TogetherWidget(), CheckinWidget(), CalendarWidget(), PingWidget(),
            MemoriesWidget(), GoalsWidget(), TreeWidget(), AvatarWidget(),
            CalendarAgeWidget(), AnniversaryWidget(), QuestionWidget(), GalaxyWidget(), FirstsWidget(),
            CouponWidget(), CouponExpiryWidget(),
        )
    }
}

class TogetherWidget : MiyoriWidget("counter", R.string.miyori_counter_widget, "counter")
class CheckinWidget : MiyoriWidget("checkin", R.string.miyori_checkin_widget, "checkin")
class CalendarWidget : MiyoriWidget("calendar", R.string.miyori_calendar_widget, "calendar")
class PingWidget : MiyoriWidget("ping", R.string.miyori_ping_widget, "ping")
class MemoriesWidget : MiyoriWidget("memories", R.string.miyori_memories_widget, "memories")
class GoalsWidget : MiyoriWidget("goals", R.string.miyori_goals_widget, "goals")
class TreeWidget : MiyoriWidget("tree", R.string.miyori_tree_widget, "tree")
class AvatarWidget : MiyoriWidget("avatar", R.string.miyori_avatar_widget, "avatar")
class CalendarAgeWidget : MiyoriWidget("calendarAge", R.string.miyori_age_widget, "counter")
class AnniversaryWidget : MiyoriWidget("anniversary", R.string.miyori_anniversary_widget, "counter")
class QuestionWidget : MiyoriWidget("question", R.string.miyori_question_widget, "questions")
class GalaxyWidget : MiyoriWidget("galaxy", R.string.miyori_galaxy_widget, "galaxy")
class FirstsWidget : MiyoriWidget("firsts", R.string.miyori_firsts_widget, "firsts")
class CouponWidget : MiyoriWidget("coupon", R.string.miyori_coupon_widget, "coupons")
class CouponExpiryWidget : MiyoriWidget("couponExpiry", R.string.miyori_coupon_expiry_widget, "coupons")

