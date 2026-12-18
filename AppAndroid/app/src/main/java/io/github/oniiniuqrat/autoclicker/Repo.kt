package io.github.oniiniuqrat.autoclicker

import android.content.Context
import io.github.oniiniuqrat.autoclicker.core.Store

/** Almacén único por proceso (actividad y servicio comparten los mismos datos). */
object Repo {
    @Volatile private var store: Store? = null
    fun store(ctx: Context): Store = store ?: synchronized(this) {
        store ?: Store(ctx.applicationContext.filesDir).also { store = it }
    }
}
