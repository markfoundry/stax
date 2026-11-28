package `in`.stax.stax

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.Calendar
import kotlin.math.roundToInt

/**
 * Bind-step helpers shared by the *WidgetProvider.kt classes. Each provider
 * owns its layout and what it shows; this file owns the part every widget
 * needs: reading the widget's size, sizing text in dp (see [WidgetSizing]),
 * the "is this data from this month" check, and re-binding on size, clock
 * and midnight changes.
 */

/** What a provider's [StaxWidgetProvider.bind] gets to work with. */
class WidgetEnv(
    val context: Context,
    val data: SharedPreferences,
    val metrics: WidgetSizing.Metrics,
    val month: MonthState,
) {
    /** Text widths in ems, measured with the device's own bold font. */
    val em: WidgetSizing.Em get() = BOLD_EM

    fun string(key: String, default: String): String = data.getString(key, default) ?: default

    /** The budget total pushed with the data, or null when none is set. */
    val budgetTotal: String? get() = data.getString("budget_total_text", null)?.takeIf { it.isNotEmpty() }

    /** Header text: the month, or "<month> budget" over a stale budget total. */
    fun headerLabel(): String =
        if (month.fresh || budgetTotal == null) month.label
        else context.getString(R.string.widget_stale_budget_label, month.label)

    /** Stale hero: the budget total when known, else a plain prompt. */
    fun staleHero(): String = budgetTotal ?: context.getString(R.string.widget_stale_open)

    /** Stale caption under [staleHero]; together they read "Open Stax to update". */
    fun staleCaption(): String =
        context.getString(if (budgetTotal != null) R.string.widget_stale_update else R.string.widget_stale_to_update)

    companion object {
        private val paint = Paint().apply {
            typeface = Typeface.DEFAULT_BOLD
            textSize = 100f
        }
        private val BOLD_EM = WidgetSizing.Em { paint.measureText(it) / 100f }
    }
}

/**
 * [fresh] is true only while the pushed numbers belong to the current
 * calendar month. [label] is the month to show: the pushed one while fresh,
 * the clock's once the month has moved on.
 */
class MonthState(val fresh: Boolean, val label: String)

fun monthState(data: SharedPreferences, now: Calendar): MonthState {
    val year = now.get(Calendar.YEAR)
    val month = now.get(Calendar.MONTH) + 1
    val fresh = WidgetMonth.isCurrent(data.getString("widget_month", null), year, month)
    val pushed = data.getString("widget_month_label", null)
    return MonthState(fresh, if (fresh && !pushed.isNullOrEmpty()) pushed else WidgetMonth.label(month))
}

/**
 * Base for every Stax widget. Subclasses supply a layout and [bind]; this
 * re-binds on the system's periodic update, on a size change, when the
 * clock or timezone changes and just after each local midnight, so a widget
 * never keeps showing last month's numbers under this month's name.
 */
abstract class StaxWidgetProvider : HomeWidgetProvider() {
    abstract val layoutId: Int

    /** Size in dp to use until the launcher reports one (the options are all 0 on the first bind). */
    abstract val fallbackBox: WidgetSizing.Box

    /** False for a widget whose content never depends on the date: it then skips the midnight alarm. */
    open val dependsOnMonth: Boolean get() = true

    protected abstract fun RemoteViews.bind(env: WidgetEnv)

    fun buildViews(
        context: Context,
        data: SharedPreferences,
        options: Bundle?,
        now: Calendar = Calendar.getInstance(),
    ): RemoteViews {
        val metrics = WidgetSizing.Metrics(sizeFrom(context, options), ratioFrom(options))
        val env = WidgetEnv(context, data, metrics, monthState(data, now))
        return RemoteViews(context.packageName, layoutId).also { it.bind(env) }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { id ->
            val views = buildViews(context, widgetData, appWidgetManager.getAppWidgetOptions(id))
            appWidgetManager.updateAppWidget(id, views)
        }
        if (dependsOnMonth) scheduleMidnightRebind(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val views = buildViews(context, HomeWidgetPlugin.getData(context), newOptions)
        appWidgetManager.updateAppWidget(appWidgetId, views)
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_REBIND, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> rebindAll(context)
            else -> super.onReceive(context, intent)
        }
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        context.getSystemService(AlarmManager::class.java)?.cancel(rebindIntent(context))
    }

    private fun rebindAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, javaClass))
        if (ids.isNotEmpty()) onUpdate(context, manager, ids)
    }

    private fun rebindIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, javaClass).setAction(ACTION_REBIND),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    /**
     * An inexact alarm (no permission needed) a minute past the next local
     * midnight; it re-arms itself because the re-bind it fires calls this
     * again. DATE_CHANGED is not an option: it is not exempt from Android
     * 8's implicit-broadcast limits, so a manifest receiver never gets it.
     */
    private fun scheduleMidnightRebind(context: Context) {
        val next = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 1)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        context.getSystemService(AlarmManager::class.java)
            ?.setAndAllowWhileIdle(AlarmManager.RTC, next.timeInMillis, rebindIntent(context))
    }

    private fun sizeFrom(context: Context, options: Bundle?): WidgetSizing.Box {
        if (options == null) return fallbackBox
        val landscape = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        val w = options.getInt(
            if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,
            0,
        )
        val h = options.getInt(
            if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
            0,
        )
        return if (w > 0 && h > 0) WidgetSizing.Box(w.toFloat(), h.toFloat()) else fallbackBox
    }

    @Suppress("DEPRECATION")
    private fun ratioFrom(options: Bundle?): Float =
        WidgetSizing.resizeRatio((options?.get("hsResizeRatio") as? Number)?.toFloat())

    companion object {
        const val ACTION_REBIND = "in.stax.stax.action.REBIND_WIDGET"
    }
}

fun RemoteViews.setTextDp(viewId: Int, dp: Float) =
    setTextViewTextSize(viewId, TypedValue.COMPLEX_UNIT_DIP, dp)

fun RemoteViews.setPaddingDp(context: Context, viewId: Int, left: Float, top: Float, right: Float, bottom: Float) {
    val density = context.resources.displayMetrics.density
    setViewPadding(
        viewId,
        (left * density).roundToInt(),
        (top * density).roundToInt(),
        (right * density).roundToInt(),
        (bottom * density).roundToInt(),
    )
}

fun RemoteViews.setPaddingDp(context: Context, viewId: Int, all: Float) =
    setPaddingDp(context, viewId, all, all, all, all)

/** Sets a height in dp where RemoteViews allows it (Android 12+); older versions keep the layout's own. */
fun RemoteViews.setHeightDp(viewId: Int, dp: Float) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        setViewLayoutHeight(viewId, dp, TypedValue.COMPLEX_UNIT_DIP)
    }
}

fun RemoteViews.show(viewId: Int, visible: Boolean) =
    setViewVisibility(viewId, if (visible) View.VISIBLE else View.GONE)

/**
 * The spent-vs-budget bar: the normal fill, or (over budget) a full crit bar
 * in its place plus the alert icon, so the state never rests on colour alone.
 * With no current figure ([show] false) neither bar nor icon is shown: an
 * empty bar would read as 0% spent.
 */
fun RemoteViews.bindBudgetBar(
    show: Boolean,
    pct: Int,
    over: Boolean,
    barId: Int,
    overBarId: Int,
    overIconId: Int,
) {
    setProgressBar(barId, 100, pct, false)
    show(barId, show && !over)
    show(overBarId, show && over)
    show(overIconId, show && over)
}

/**
 * Maps the `over_budget` flag HomeWidgetService pushes (see
 * lib/services/home_widget_service_io.dart) to a text color - used by every
 * widget that shows a "left"/"over budget" figure.
 */
fun Context.overBudgetColor(overBudget: Boolean): Int =
    getColor(if (overBudget) R.color.stax_crit else R.color.stax_ink2)

/**
 * Maps the `trend_direction` string HomeWidgetService pushes ("up"/"down"/
 * "flat") to a text color for the Spend Trend widgets' delta figure.
 */
fun Context.trendDirectionColor(direction: String?): Int =
    getColor(
        when (direction) {
            "up" -> R.color.stax_warn
            "down" -> R.color.stax_good
            else -> R.color.stax_ink2
        },
    )

/**
 * Decodes the bitmap HomeWidgetService rendered via home_widget's
 * `renderFlutterWidget` at [path] into [imageViewId], or hides that
 * ImageView - rather than crashing the widget's onUpdate - if it hasn't
 * been rendered yet (e.g. the very first update, before any sync has
 * completed) or the file is missing/corrupt.
 */
fun RemoteViews.bindBitmapOrHide(imageViewId: Int, path: String?) {
    val bitmap = path?.let { BitmapFactory.decodeFile(it) }
    if (bitmap != null) {
        setImageViewBitmap(imageViewId, bitmap)
        setViewVisibility(imageViewId, View.VISIBLE)
    } else {
        setViewVisibility(imageViewId, View.GONE)
    }
}
