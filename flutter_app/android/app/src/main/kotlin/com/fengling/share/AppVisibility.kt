package com.fengling.share

import android.app.Activity
import android.app.Application
import android.os.Bundle

import com.fengling.share.service.MessageNotifier

/**
 * 前台判定：数 `onActivityStarted/Stopped`（设计 §3.2）。
 *
 * 不用 Dart 告诉原生「在不在前台」：Flutter engine 与 Activity 的生命周期不同步，
 * 用户在系统弹窗、分屏、画中画时两边会各说各话。Activity 计数是系统的真实状态。
 *
 * 局限：它只知道「Activity 在栈顶时 started 计数 > 0」，App 被划掉后进程若还活着，
 * 计数会回到 0 —— 这正是我们要的「后台」。
 */
object AppVisibility {

    @Volatile
    private var startedCount = 0

    @Volatile
    private var registered = false

    val isForeground: Boolean
        get() = startedCount > 0

    /** 幂等；`MainActivity.configureFlutterEngine` 里调一次就够。 */
    fun register(app: Application) {
        if (registered) return
        registered = true
        app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityStarted(activity: Activity) {
                startedCount++
                // 回前台就把「N 条新消息」的折叠计数清零，下次进后台从 1 开始
                if (startedCount == 1) MessageNotifier.resetCounters()
            }

            override fun onActivityStopped(activity: Activity) {
                if (startedCount > 0) startedCount--
            }

            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
            override fun onActivityResumed(activity: Activity) = Unit
            override fun onActivityPaused(activity: Activity) = Unit
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
            override fun onActivityDestroyed(activity: Activity) = Unit
        })
    }
}
