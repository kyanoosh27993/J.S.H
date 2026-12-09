// تقویم شمسی (جلالی) ↔ میلادی — الگوریتم استاندارد + اعداد فارسی
package main

import (
        "errors"
        "fmt"
        "strconv"
        "strings"
        "time"
        "unicode"
)

func timeUTC(y, m, d, h int) time.Time {
        return time.Date(y, time.Month(m), d, h, 0, 0, 0, time.UTC)
}

func nowUTC() time.Time { return time.Now().UTC() }

// epochDate — تاریخ بدون ساعت برای مقایسه روزها
type epochDate struct{ y, m, d int }

func (e epochDate) daysFromEpoch() int64 {
        return int64(time.Date(e.y, time.Month(e.m), e.d, 12, 0, 0, 0, time.UTC).Unix() / 86400)
}

func (e epochDate) after(o epochDate) bool {
        return e.daysFromEpoch() > o.daysFromEpoch()
}

func todayLocalDate() epochDate {
        n := time.Now()
        return epochDate{y: n.Year(), m: int(n.Month()), d: n.Day()}
}

func epochFromDays(days int64) epochDate {
        t := time.Unix(days*86400+43200, 0).UTC()
        return epochDate{y: t.Year(), m: int(t.Month()), d: t.Day()}
}

// toJalali — میلادی → جلالی (الگوریتم استاندارد jdf — دقیق و پایدار)
func toJalali(g epochDate) epochDate {
        gy, gm, gd := g.y, g.m, g.d
        gDM := [12]int{0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334}
        gy2 := gy
        if gm > 2 {
                gy2 = gy + 1
        }
        days := int64(355666) + 365*int64(gy) +
                int64((gy2+3)/4) - int64((gy2+99)/100) + int64((gy2+399)/400) +
                int64(gd) + int64(gDM[gm-1])
        jy := int64(-1595) + 33*(days/12053)
        days %= 12053
        jy += 4 * (days / 1461)
        days %= 1461
        if days > 365 {
                jy += (days - 1) / 365
                days = (days - 1) % 365
        }
        var jm, jd int64
        if days < 186 {
                jm = 1 + (days / 31)
                jd = 1 + (days % 31)
        } else {
                jm = 7 + ((days - 186) / 30)
                jd = 1 + ((days - 186) % 30)
        }
        return epochDate{y: int(jy), m: int(jm), d: int(jd)}
}

// toGregorian — جلالی → میلادی (الگوریتم استاندارد jdf)
func toGregorian(j epochDate) epochDate {
        jy, jm, jd := int64(j.y), int64(j.m), int64(j.d)
        jy += 1595
        days := int64(-355668) + 365*jy + (jy/33)*8 + ((jy%33)+3)/4 + jd
        if jm < 7 {
                days += (jm - 1) * 31
        } else {
                days += (jm-7)*30 + 186
        }
        gy := int64(400 * (days / 146097))
        days %= 146097
        if days > 36524 {
                days--
                gy += 100 * (days / 36524)
                days %= 36524
                if days >= 365 {
                        days++
                }
        }
        gy += 4 * (days / 1461)
        days %= 1461
        if days > 365 {
                gy += (days - 1) / 365
                days = (days - 1) % 365
        }
        gd := days + 1
        leap := (gy%4 == 0 && gy%100 != 0) || gy%400 == 0
        salA := [13]int64{0, 31, 28 + boolToInt64(leap), 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
        var gm int64
        for gm = 0; gm < 13 && gd > salA[gm]; gm++ {
                gd -= salA[gm]
        }
        return epochDate{y: int(gy), m: int(gm), d: int(gd)}
}

func boolToInt64(b bool) int64 {
        if b {
                return 1
        }
        return 0
}

func jalaliMonthLen(jy, jm int) int {
        if jm <= 6 {
                return 31
        }
        if jm <= 11 {
                return 30
        }
        // اسفند — کبیسه: الگوریتمBirashk ساده — با چرخه ۳۳ ساله
        if isJalaliLeap(jy) {
                return 30
        }
        return 29
}

func isJalaliLeap(jy int) bool {
        // مقایسه با طول سال میلادیِ معادل — ساده و دقیق
        g := toGregorian(epochDate{y: jy, m: 12, d: 29})
        g2 := toGregorian(epochDate{y: jy + 1, m: 1, d: 1})
        return int(g2.daysFromEpoch()-g.daysFromEpoch()) == 2
}

// parseShamsiDate — «۱۴۰۵/۱۲/۲۹» یا «1405-12-29» با ارقام فارسی/عربی
func parseShamsiDate(s string) (epochDate, error) {
        s = toEnglishDigitsStr(strings.TrimSpace(s))
        s = strings.NewReplacer("-", "/", "٫", "/", ".", "/").Replace(s)
        parts := strings.Split(s, "/")
        if len(parts) != 3 {
                return epochDate{}, errors.New("قالب تاریخ شمسی درست نیست — نمونه: ۱۴۰۶/۰۹/۰۴")
        }
        y, err1 := strconv.Atoi(strings.TrimSpace(parts[0]))
        m, err2 := strconv.Atoi(strings.TrimSpace(parts[1]))
        d, err3 := strconv.Atoi(strings.TrimSpace(parts[2]))
        if err1 != nil || err2 != nil || err3 != nil {
                return epochDate{}, errors.New("قالب تاریخ شمسی درست نیست — نمونه: ۱۴۰۶/۰۹/۰۴")
        }
        if y < 1300 || y > 1500 || m < 1 || m > 12 || d < 1 || d > jalaliMonthLen(y, m) {
                return epochDate{}, errors.New("تاریخ شمسی نامعتبر است")
        }
        return epochDate{y: y, m: m, d: d}, nil
}

// parseGregorianDate — «2026-12-07»
func parseGregorianDate(s string) (epochDate, error) {
        s = toEnglishDigitsStr(strings.TrimSpace(s))
        parts := strings.Split(s, "-")
        if len(parts) != 3 {
                return epochDate{}, errors.New("قالب تاریخ میلادی درست نیست — نمونه: 2026-12-31")
        }
        y, err1 := strconv.Atoi(parts[0])
        m, err2 := strconv.Atoi(parts[1])
        d, err3 := strconv.Atoi(parts[2])
        if err1 != nil || err2 != nil || err3 != nil {
                return epochDate{}, errors.New("قالب تاریخ میلادی درست نیست")
        }
        return epochDate{y: y, m: m, d: d}, nil
}

// expiryEndOfDayUTC — پایان روز شمسی به UTC 23:59:59 (الگوی ابزار سازنده Dart)
func expiryEndOfDayUTC(j epochDate) time.Time {
        g := toGregorian(j)
        return time.Date(g.y, time.Month(g.m), g.d, 23, 59, 59, 0, time.UTC)
}

// expiryNoonUTC — ساعت ۱۲ ظهر UTC روز پایان (الگوی ActivationCodec.generate)
func expiryNoonUTC(j epochDate) time.Time {
        g := toGregorian(j)
        return time.Date(g.y, time.Month(g.m), g.d, 12, 0, 0, 0, time.UTC)
}

// isoUTC — قالب Dart toIso8601String برای DateTime UTC (با میلی‌ثانیه .000Z)
func isoUTC(t time.Time) string {
        return t.UTC().Format("2006-01-02T15:04:05.000Z")
}

// parseISOUTC — تجزیه رشته ISO Dart («2027-01-01T23:59:59.000Z» یا بدون Z)
func parseISOUTC(s string) (time.Time, error) {
        for _, layout := range []string{
                "2006-01-02T15:04:05.000Z",
                "2006-01-02T15:04:05Z",
                "2006-01-02T15:04:05.000",
                "2006-01-02T15:04:05",
                "2006-01-02",
        } {
                if t, err := time.Parse(layout, s); err == nil {
                        if !strings.HasSuffix(s, "Z") {
                                // بدون Z — همان زمان به‌مثابه UTC در نظر گرفته می‌شود (رفتار Dart DateTime.parse)
                                t = time.Date(t.Year(), t.Month(), t.Day(), t.Hour(), t.Minute(), t.Second(), t.Nanosecond(), time.UTC)
                        }
                        return t, nil
                }
        }
        return time.Time{}, fmt.Errorf("ISO نامعتبر: %s", s)
}

// toEnglishDigitsStr — ارقام فارسی/عربی → انگلیسی
func toEnglishDigitsStr(s string) string {
        var sb strings.Builder
        for _, r := range s {
                switch {
                case r >= '۰' && r <= '۹':
                        sb.WriteRune(rune('0' + (r - '۰')))
                case r >= '٠' && r <= '٩':
                        sb.WriteRune(rune('0' + (r - '٠')))
                default:
                        sb.WriteRune(r)
                }
        }
        return sb.String()
}

// toPersianDigits — خروجی خوانا برای کاربر
func toPersianDigits(s string) string {
        var sb strings.Builder
        for _, r := range s {
                if r >= '0' && r <= '9' {
                        sb.WriteRune(rune('۰' + (r - '0')))
                } else {
                        sb.WriteRune(r)
                }
        }
        return sb.String()
}

// isPersianRune برای راست‌چین‌سازی کنسول (بلااستفاده — برای گسترش آینده)
func isPersianRune(r rune) bool {
        return unicode.Is(unicode.Arabic, r)
}

// shamsiTodayStr — امروز شمسی برای گزارش‌ها
func shamsiTodayStr() string {
        return formatJalali(todayLocalDate())
}

func formatJalali(j epochDate) string {
        return fmt.Sprintf("%d/%02d/%02d", j.y, j.m, j.d)
}
