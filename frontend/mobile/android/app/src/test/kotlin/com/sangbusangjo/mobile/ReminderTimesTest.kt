package com.sangbusangjo.mobile

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReminderTimesTest {
    private val hour = 60L * 60 * 1000
    private val day = 24 * hour
    private val now = 1_800_000_000_000L

    @Test
    fun rebootKeepsFutureAlarmsAndReportsARecentMissedOne() {
        val plan = ReminderTimes.bootPlan(listOf(now - 5 * hour, now + hour, now + 2 * day), now)
        assertTrue(plan.missed)
        assertEquals(listOf(now + hour, now + 2 * day), plan.upcoming)
    }

    @Test
    fun rebootDropsOldMissedAlarmsWithoutAnnouncingThem() {
        val plan = ReminderTimes.bootPlan(listOf(now - 3 * day - 1, now + day), now)
        assertFalse(plan.missed)
        assertEquals(listOf(now + day), plan.upcoming)
    }

    @Test
    fun missedWindowIncludesExactlyThreeDaysAndTheMomentOfBoot() {
        assertTrue(ReminderTimes.bootPlan(listOf(now - 3 * day), now).missed)
        assertTrue(ReminderTimes.bootPlan(listOf(now), now).missed)
        assertFalse(ReminderTimes.bootPlan(listOf(now + 1), now).missed)
    }

    @Test
    fun rebootWithNothingStoredDoesNothing() {
        val plan = ReminderTimes.bootPlan(emptyList(), now)
        assertFalse(plan.missed)
        assertTrue(plan.upcoming.isEmpty())
    }

    @Test
    fun twoMissedAlarmsStillAnnounceOnceAndNothingStaysArmed() {
        val plan = ReminderTimes.bootPlan(listOf(now - 2 * hour, now - hour), now)
        assertTrue(plan.missed)
        assertTrue(plan.upcoming.isEmpty())
    }

    @Test
    fun parseIgnoresUnreadableLinesAndKeepsALoneNumberFromTheOldFormat() {
        assertEquals(listOf(5L, 7L), ReminderTimes.parse("7\n\nabc\n 5 \n7"))
        assertEquals(listOf(1_800_000_000_000L), ReminderTimes.parse("1800000000000"))
        assertEquals(emptyList<Long>(), ReminderTimes.parse(""))
    }

    @Test
    fun serializeAndParseRoundTrip() {
        val times = listOf(1L, 2L, 3L)
        assertEquals(times, ReminderTimes.parse(ReminderTimes.serialize(times)))
    }

    @Test
    fun alarmFiresOnlyWhenStoredAndDue() {
        val stored = listOf(now - hour, now + hour)
        assertTrue(ReminderTimes.isDue(stored, now - hour, now))
        assertFalse(ReminderTimes.isDue(stored, now + hour, now))
        assertFalse(ReminderTimes.isDue(stored, now - 2 * hour, now))
    }

    @Test
    fun schedulableDeduplicatesSortsAndCaps() {
        val many = (1..40).map { now + it * hour } + listOf(now + hour)
        val result = ReminderTimes.schedulable(many.reversed())
        assertEquals(ReminderTimes.maxAlarms, result.size)
        assertEquals(now + hour, result.first())
        assertEquals(result.sorted(), result)
    }
}
