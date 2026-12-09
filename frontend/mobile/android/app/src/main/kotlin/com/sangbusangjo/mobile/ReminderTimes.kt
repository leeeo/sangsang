package com.sangbusangjo.mobile

/** Reminder-list decisions without Android types, so the JVM can unit test them. */
object ReminderTimes {
    /** A reminder that passed while the phone was off is still announced for this long. */
    const val missedWindowMs = 3L * 24 * 60 * 60 * 1000
    const val maxAlarms = 30

    /** One epoch-millisecond value per line; unreadable lines are ignored. */
    fun parse(text: String): List<Long> =
        text.lines().mapNotNull { it.trim().toLongOrNull() }.distinct().sorted()

    fun serialize(times: List<Long>): String = times.joinToString("\n")

    /** Future times to arm, earliest first, capped. */
    fun schedulable(requested: List<Long>): List<Long> =
        requested.distinct().sorted().take(maxAlarms)

    /** An alarm counts only while it is still stored and its time has come. */
    fun isDue(stored: List<Long>, intended: Long, now: Long): Boolean =
        intended in stored && intended <= now

    class BootPlan(val missed: Boolean, val upcoming: List<Long>)

    /**
     * After a reboot or an app update: the future alarms to arm again, and
     * whether a reminder passed recently enough while nothing was armed to be
     * announced once. Older ones are dropped.
     */
    fun bootPlan(stored: List<Long>, now: Long): BootPlan = BootPlan(
        missed = stored.any { it <= now && now - it <= missedWindowMs },
        upcoming = stored.filter { it > now }.sorted(),
    )
}
