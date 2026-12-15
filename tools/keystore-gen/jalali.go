// تقویم شمسی (جلالی) — زیرمجموعهٔ مینیمال برای تاریخ برگه (الگوریتم استاندارد jdf)
package main

import "fmt"

// epochDate — تاریخ بدون ساعت
type epochDate struct{ y, m, d int }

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
	salA := [13]int64{0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
	if leap {
		salA[2] = 29
	}
	var gm int64
	for gm = 0; gm < 13 && gd > salA[gm]; gm++ {
		gd -= salA[gm]
	}
	return epochDate{y: int(gy), m: int(gm), d: int(gd)}
}

func todayLocalDate() epochDate {
	n := timeNowLocal()
	return epochDate{y: n.Year(), m: int(n.Month()), d: n.Day()}
}

func formatJalali(j epochDate) string {
	return fmt.Sprintf("%d/%02d/%02d", j.y, j.m, j.d)
}
