package app.miyori.miyori

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.util.Base64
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

abstract class MiyoriWidget(
    val section: String,
    private val heading: Int,
    private val fallback: String,
) : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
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
        val publicPicture by lazy { published?.optString("picture")?.takeIf { it.isNotEmpty() && it.length <= 140_000 }
            ?.let { encoded -> runCatching {
                val data = Base64.decode(encoded, Base64.DEFAULT)
                BitmapFactory.decodeByteArray(data, 0, data.size)
            }.getOrNull() } }
        val home = "miyori://open/v1/$fallback"
        val filtered by lazy { published?.let { redacted(it, today) } }
        for (id in appWidgetIds) {
            val privateMode = settings.getBoolean("private/$id", false)
            val row = if (privateMode) filtered else published
            val events = if (section == "calendar" && row != null) calendarRows(row, today) else emptyList()
            val value = if (row == null) display.getString(R.string.widget_open)
                else render(display, snapshot, row, today, events)
            val route = (if (section == "calendar") events.firstOrNull() else row)
                ?.optString("link")?.ifBlank { null } ?: home
            val picture = if (privateMode) null else publicPicture
            val options = manager.getAppWidgetOptions(id)
            val expanded = !settings.getBoolean("compact/$id", false) &&
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) >= 146 &&
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= 180
            val root = RemoteViews(context.packageName,
                if (expanded) R.layout.widget_expanded else R.layout.together_widget)
            root.setTextViewText(R.id.widget_heading, display.getString(heading))
            root.setTextViewText(R.id.widget_days, value)
            root.setViewVisibility(R.id.widget_picture, if (picture == null) View.GONE else View.VISIBLE)
            if (picture != null) root.setImageViewBitmap(R.id.widget_picture, picture)
            root.setOnClickPendingIntent(R.id.widget_root, open(context, id * 4,
                if (expanded && section == "calendar") home else route))
            if (expanded) {
                root.setOnClickPendingIntent(R.id.widget_days, open(context, id * 4 + 1, route))
                val details = if (row == null) emptyList() else details(display, snapshot, row, today, events)
                for ((index, view) in listOf(R.id.widget_secondary, R.id.widget_tertiary).withIndex()) {
                    val detail = details.getOrNull(index)
                    root.setViewVisibility(view, if (detail == null) View.GONE else View.VISIBLE)
                    if (detail != null) {
                        root.setTextViewText(view, detail.first)
                        root.setOnClickPendingIntent(view, open(context, id * 4 + index + 2, detail.second ?: route))
                    }
                }
            } else {
                root.setTextViewText(R.id.widget_ping, display.getString(R.string.widget_open))
            }
            manager.updateAppWidget(id, root)
        }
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
                val start = date(row, "start") ?: return emptyList()
                var next = start.withYear(today.year)
                if (next.isBefore(today) || next == start) next = start.withYear(today.year + 1)
                val label = dateLabel(context, next)
                listOf(context.getString(R.string.widget_next_anniversary, label) to null)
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

