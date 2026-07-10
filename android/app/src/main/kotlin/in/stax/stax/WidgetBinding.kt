package `in`.stax.stax

import android.content.Context
import android.graphics.BitmapFactory
import android.view.View
import android.widget.RemoteViews

/**
 * Bind-step helpers shared by more than one *WidgetProvider.kt - each
 * provider still owns its own onUpdate and layout, this only factors out
 * the handful of bind steps that would otherwise be identical across them.
 */

/**
 * Maps the `over_budget` flag HomeWidgetService pushes (see
 * lib/services/home_widget_service.dart) to a text color - used by every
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
            "up" -> R.color.stax_crit
            "down" -> R.color.stax_brand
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
