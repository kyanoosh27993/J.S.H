### 1) ماتریس تست اتمیک «۰ تا ۱۰۰»

| ردیف | حوزه | ویجت/تابع | ورودی تست | خروجی مورد انتظار | وضعیت |
|------|------|-----------|-----------|-----------------|--------|
| 1 | پذیرش | فیلد شماره تماس | 09123456789 (۱۱ رقم) | ثبت موفق | ۰-۱۰۰ |
| 2 | پذیرش | فیلد شماره تماس | 0912345678 (۱۰ رقم) | خطا: "شماره تماس نامعتبر" | ۰-۱۰۰ |
| 3 | پذیرش | فیلد شماره تماس | "" | خطا: "فیلد اجباری است" | ۰-۱۰۰ |
| 4 | فاکتور فروش | فیلد مبلغ تخفیف | -10000 | خطا: "مبلغ تخفیف نمی‌تواند منفی باشد" | ۰-۱۰۰ |
| 5 | فاکتور فروش | فیلد مبلغ تخفیف | 0 | تخفیف ۰% محاسبه شود | ۰-۱۰۰ |
| 6 | فاکتور فروش | فیلد مبلغ تخفیف | 1000000 | تخفیف ۱۰۰% محاسبه شود | ۰-۱۰۰ |
| 7 | فاکتور فروش | فیلد مبلغ تخفیف | 1000001 | خطا: "تخفیف بیش از ۱۰۰% مجاز نیست" | ۰-۱۰۰ |
| 8 | انبار | جستجوی محصول | "کالایA" (تکراری) | نمایش لیست همه موارد | ۰-۱۰۰ |
| 9 | انبار | جستجوی محصول | "کالایغیرموجود" | پیام "هیچ موردی یافت نشد" | ۰-۱۰۰ |
| 10 | دفتر حساب | انتقال وجه | مبلغ: 0 | خطا: "مبلغ باید بزرگتر از صفر باشد" | ۰-۱۰۰ |
| ... | ... | ... | ... | ... | ... |

### 2) ۳ تست مرزی حیاتی برای حوزه‌های مالی

| حوزه | تست مرزی ۱ | تست مرزی ۲ | تست مرزی ۳ |
|------|-------------|-------------|-------------|
| فاکتور فروش | مبلغ فروش: 0 (حداقل) | تخفیف: 100% (حداکثر) | تعداد اقلام: 1000 (حداکثر) |
| فاکتور خرید | مبلغ خرید: 0 (حداقل) | مالیات: 100% (حداکثر) | تعداد اقلام: 1000 (حداکثر) |
| برگشت از فروش | مبلغ برگشت: > مبلغ اصلی | تاریخ برگشت: بعد از ۱ سال | کالا: غیرقابل برگشت |
| ابطال فاکتور | ابطال جزئی (یک کالا) | ابطال کامل (همه کالاها) | ابطال با پرداخت قبلی |
| پیش‌فاکتور | تاریخ: ۱ سال آینده | تخفیف: 0% | مدت اعتبار: 0 روز |
| صندوق | بازگشایی با مانده منفی | بستن با تفاوت کمتر از ۱۰۰ تومان | گزارش روزانه با تراکنش‌های همزمان |
| بانک | انتقال وجه: 0 ریال | انتقال به حساب غیرفعال | تسویه با مانده منفی |
| دفتر حساب | مانده منفی بدون مجوز | تراکنش همزمان | بستن دوره با تراکنش ناتمام |
| انبار | کالا با قیمت 0 | کالا با موجودی منفی | کالا با وزن 0 |
| بهای تمام‌شده | سربار: 100% (حداکثر) | دستمزد: 0 (حداقل) | تاریخ: ۱ سال قبل |
| مراحل کار | جابجایی به مرحله 0 | جابجایی از آخرین مرحله | توقف بین مراحل |

### 3) widget_test برای فرم پذیرش و جابجایی مرحله

```dart
void main() {
  testWidgets('پذیرش و جابجایی مرحله', (WidgetTester tester) async {
    // ساخت ویجت
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: IntakeForm())));
    
    // پیدا کردن کلیدها با نام
    final nextButton = find.byKey(const Key('intake_next_stage'));
    final prevButton = find.byKey(const Key('intake_prev_stage'));
    final stageField = find.byKey(const Key('intake_current_stage'));
    
    // تست جابجایی به مرحله بعد
    await tester.tap(nextButton);
    await tester.pumpAndSettle();
    
    // بررسی مرحله جدید
    expect(find.text('مرحله ۲'), findsOneWidget);
    
    // تست جابجایی به مرحله قبل
    await tester.tap(prevButton);
    await tester.pumpAndSettle();
    
    // بررسی بازگشت به مرحله قبلی
    expect(find.text('مرحله ۱'), findsOneWidget);
    
    // تست ورود مستقیم به مرحله
    await tester.enterText(stageField, '۳');
    await tester.tap(find.byKey(const Key('intake_goto_stage')));
    await tester.pumpAndSettle();
    
    // بررسی پرش به مرحله مشخص
    expect(find.text('مرحله ۳'), findsOneWidget);
  });
}
```

### 4) گارد رگرسیون و شمارش تست‌ها

**گارد رگرسیون (Test Guard):**
گارد رگرسیون مکانیزمی برای جلوگیری از شکست تست‌ها پس از رفع باگ است. این مکانیزم با استفاده از اثر انگشت (fingerprint) از تست‌ها محافظت می‌کند.

**پیاده‌سازی در Flutter:**

```dart
class RegressionTestGuard {
  static final Map<String, int> _testCounts = {};
  static const int _maxRetries = 3;
  
  static void guard(String testId, VoidCallback test) {
    _testCounts[testId] = (_testCounts[testId] ?? 0) + 1;
    
    if (_testCounts[testId] > _maxRetries) {
      throw Exception('تست $testId بیش از $_maxRetries بار شکست خورده است!');
    }
    
    try {
      test();
    } catch (e) {
      if (_testCounts[testId] >= _maxRetries) {
        throw Exception('تست $testId به حداکثر تلاش‌ها رسیده است: ${e.toString()}');
      }
      rethrow;
    }
  }
}

// استفاده در تست
testWidgets('تست مالی با گارد', (WidgetTester tester) async {
  RegressionTestGuard.guard('financial_test', () async {
    // تست مالی
    await tester.tap(find.byKey(const Key('calculate_tax')));
    await tester.pumpAndSettle();
    expect(find.text('مالیات محاسبه شده'), findsOneWidget);
  });
});
```

**شمارش تست‌ها قفل کردن:**
برای قفل کردن شمارش تست‌ها، می‌توانید از یک فایل پیکربندی استفاده کنید:

```dart
// test_config.json
{
  "locked_tests": {
    "financial_test": true,
    "inventory_test": false
  }
}
```

و در کلاس گارد:

```dart
class RegressionTestGuard {
  static bool _isTestLocked(String testId) {
    final config = json.decode(File('test_config.json').readAsStringSync());
    return config['locked_tests'][testId] ?? false;
  }
  
  static void guard(String testId, VoidCallback test) {
    if (_isTestLocked(testId)) {
      throw Exception('تست $testId قفل شده است و قابل اجرا نیست!');
    }
    
    // بقیه کدها
  }
}
```