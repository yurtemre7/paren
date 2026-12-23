import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import 'package:paren/classes/api_currency.dart';
import 'package:paren/classes/api_rate.dart';
import 'package:paren/classes/currency.dart';
import 'package:paren/classes/favorite_conversion.dart';
import 'package:paren/classes/sheet.dart';
import 'package:paren/classes/sheet_entry.dart';
import 'package:paren/l10n/app_localizations.dart';
import 'package:paren/l10n/app_localizations_extension.dart';
import 'package:paren/providers/constants.dart';
import 'package:paren/providers/extensions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Paren extends GetxController {
  final dio = Dio(BaseOptions(baseUrl: baseUrl));
  final sp = SharedPreferencesAsync();

  final currencies = <Currency>[].obs;
  final latestTimestamp = DateTime.now().obs;

  final fromCurrency = 'jpy'.obs;
  final toCurrency = 'eur'.obs;

  final appColor = Colors.orange.getValue.obs;
  final appThemeMode = ThemeMode.system.obs;
  final currentAppLocale = AppLocalizations.supportedLocales.first.obs;
  final conv1Size = 20.0.obs;
  final conv2Size = 16.0.obs;
  final convSizeRanges = (min: 14.0, max: 34.0);
  final calculatorInputHeight = 225.0.obs;
  final calculatorInputHeightRange = (min: 175.0, max: 300.0);

  final favorites = <FavoriteConversion>[].obs;
  final sheets = <Sheet>[].obs;
  final customRates = <String, double>{}.obs;

  final currencyTextInput = '1'.obs;
  final currentPage = 1.obs;
  final isEditingSheets = false.obs;
  final loading = true.obs;

  Paren();

  Future<void> init() async {
    await Future.wait([
      initCurrencies(),
      initFavorites(),
      initSheets(),
      initCustomRates(),
    ]);

    updateWidgetData();
  }

  Future<void> reset() async {
    await sp.clear();
    latestTimestamp.value = DateTime.now();
    fromCurrency.value = 'eur';
    toCurrency.value = 'jpy';
    appColor.value = Colors.orange.getValue;
    appThemeMode.value = ThemeMode.system;
    currentAppLocale.value = AppLocalizations.supportedLocales.first;
    conv1Size.value = 20.0;
    conv2Size.value = 16.0;
    calculatorInputHeight.value = 225.0;
    clearFavorites();
    clearSheets();
    customRates.clear();
    isEditingSheets.value = false;
  }

  Future<void> fetchCurrencyDataOnline() async {
    try {
      loading.value = true;
      logMessage('Fetching currency data online');
      var responds = await Future.wait([
        dio.get(latestRates),
        dio.get(currencieNames),
      ]);
      var rates = (responds[0].data as List)
          .map(
            (json) => ApiRate.fromJson(Map<String, dynamic>.from(json as Map)),
          )
          .toList();
      var currencyInfoByCode = <String, ApiCurrency>{};
      for (var json in responds[1].data as List) {
        var currencyInfo = ApiCurrency.fromJson(
          Map<String, dynamic>.from(json as Map),
        );
        currencyInfoByCode[currencyInfo.isoCode.toLowerCase()] = currencyInfo;
      }
      var seenIds = <String>{};
      var onlineCurrencies = <Currency>[];

      for (var rate in rates) {
        var id = rate.quote.toLowerCase();
        if (!seenIds.add(id)) continue;

        var currencyInfo = currencyInfoByCode[id];
        if (currencyInfo != null) {
          var symbol = currencyInfo.symbol?.trim();
          onlineCurrencies.add(
            Currency(
              id: id,
              name: currencyInfo.name,
              // ISO code is an unambiguous fallback when no symbol is known.
              symbol: symbol != null && symbol.isNotEmpty
                  ? symbol
                  : currencyInfo.isoCode,
              rate: rate.rate,
            ),
          );
        }
      }

      if (onlineCurrencies.isEmpty) {
        throw const FormatException('No usable currency rates were returned.');
      }

      onlineCurrencies.sort((c1, c2) => c1.name.compareTo(c2.name));

      currencies.value = onlineCurrencies;
      var availableCurrencyIds = onlineCurrencies
          .map((currency) => currency.id)
          .toSet();
      if (!availableCurrencyIds.contains(fromCurrency.value.toLowerCase())) {
        fromCurrency.value = onlineCurrencies.first.id;
      }
      if (!availableCurrencyIds.contains(toCurrency.value.toLowerCase())) {
        toCurrency.value = onlineCurrencies.first.id;
      }
      updateCurrencies();
      updateDefaultConversion();
      updateWidgetData();
    } catch (error, stackTrace) {
      logError(
        'Error fetching currency data',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      loading.value = false;
    }
  }

  Future<void> updateCurrencies() async {
    var currencyList = currencies.map((e) => json.encode(e.toJson())).toList();
    latestTimestamp.value = DateTime.now();
    await Future.wait([
      sp.setStringList('currencies', currencyList),
      sp.setString('latestTimestamp', latestTimestamp.value.toString()),
    ]);
  }

  Future<void> updateDefaultConversion() async {
    await Future.wait([
      sp.setString('fromC', fromCurrency.value.toLowerCase()),
      sp.setString('toC', toCurrency.value.toLowerCase()),
    ]);
  }

  Future<void> saveSettings() async {
    await Future.wait([
      sp.setInt('appColor', appColor.value),
      sp.setInt('appThemeMode', appThemeMode.value.index),
      sp.setString('currentAppLocale', currentAppLocale.value.languageCode),
      sp.setDouble('conv1Size', conv1Size.value),
      sp.setDouble('conv2Size', conv2Size.value),
      sp.setDouble('calculatorInputHeight', calculatorInputHeight.value),
    ]);
  }

  Future<void> initSettings() async {
    var appColorValue = await sp.getInt('appColor');
    appColor.value = appColorValue ?? Colors.orange.getValue;

    var appThemeModeValue = await sp.getInt('appThemeMode');
    appThemeMode.value =
        ThemeMode.values[appThemeModeValue ?? ThemeMode.system.index];

    var currentAppLocaleValue = await sp.getString('currentAppLocale');
    currentAppLocale.value = currentAppLocaleValue != null
        ? Locale(currentAppLocaleValue)
        : AppLocalizations.supportedLocales.first;

    var conv1Value = await sp.getDouble('conv1Size');
    conv1Size.value = conv1Value ?? 20.0;

    var conv2Value = await sp.getDouble('conv2Size');
    conv2Size.value = conv2Value ?? 16.0;

    var calculatorInputHeightValue = await sp.getDouble(
      'calculatorInputHeight',
    );
    calculatorInputHeight.value = calculatorInputHeightValue ?? 225.0;
    if (calculatorInputHeight.value > calculatorInputHeightRange.max) {
      calculatorInputHeight.value = calculatorInputHeightRange.max;
    }
    if (calculatorInputHeight.value < calculatorInputHeightRange.min) {
      calculatorInputHeight.value = calculatorInputHeightRange.min;
    }

    saveSettings();
  }

  Future<void> initCurrencies() async {
    var currencyList = await sp.getStringList('currencies') ?? [];
    try {
      var loadedCurrencies = currencyList
          .map(
            (e) => Currency.fromJson(Map<String, dynamic>.from(json.decode(e))),
          )
          .toList();

      var seenIds = <String>{};
      var uniqueCurrencies = <Currency>[];
      for (var currency in loadedCurrencies) {
        if (seenIds.add(currency.id.toLowerCase())) {
          uniqueCurrencies.add(currency);
        }
      }

      currencies.value = uniqueCurrencies;

      if (uniqueCurrencies.length != loadedCurrencies.length) {
        var cleanedList = uniqueCurrencies
            .map((e) => json.encode(e.toJson()))
            .toList();
        await sp.setStringList('currencies', cleanedList);
      }
    } catch (error, stackTrace) {
      logError('An error happened.', error: error, stackTrace: stackTrace);
    }

    if (currencies.isEmpty) {
      await fetchCurrencyDataOnline();
    }

    var today = DateTime.now();
    var yesterday = DateTime.now().subtract(1.days);
    var latestTimestampString = await sp.getString('latestTimestamp');
    latestTimestamp.value = latestTimestampString != null
        ? DateTime.parse(latestTimestampString)
        : yesterday;

    var fromCString = await sp.getString('fromC') ?? 'eur';
    fromCurrency.value = fromCString.toLowerCase();

    var toCString = await sp.getString('toC') ?? 'jpy';
    toCurrency.value = toCString.toLowerCase();

    var hasFromCurrency = currencies.any(
      (currency) =>
          fromCurrency.value.toUpperCase() == currency.id.toUpperCase(),
    );

    if (!hasFromCurrency) {
      fromCurrency.value = currencies.first.id.toString().toLowerCase();
    }

    var hasToCurrency = currencies.any(
      (currency) =>
          (toCurrency.value.toUpperCase()) == currency.id.toUpperCase(),
    );
    if (!hasToCurrency) {
      toCurrency.value = currencies.first.id.toString().toLowerCase();
    }

    if (today.difference(latestTimestamp.value).abs() >= 1.days) {
      await fetchCurrencyDataOnline();
    }
  }

  Future<void> updateWidgetData() async {
    if (!(GetPlatform.isIOS || GetPlatform.isAndroid) || kIsWeb) {
      logMessage('Not updating widget, unsupported platform.');
      return;
    }
    if (currencies.isEmpty) {
      logMessage('No currencies, can\'t update widgets');
      return;
    }
    var widgetsPinned = await HomeWidget.getInstalledWidgets();
    if (widgetsPinned.isEmpty) {
      logMessage('No widgets pinned');
      return;
    }

    logMessage('Updating widgets');

    var fromCurrency = currencies.firstWhere(
      (currency) => currency.id == this.fromCurrency.value,
      orElse: () => currencies.first,
    );
    var toCurrency = currencies.firstWhere(
      (currency) => currency.id == this.toCurrency.value,
      orElse: () => currencies.first,
    );

    var fromRate = fromCurrency.rate;
    var toRate = toCurrency.rate;

    var inputConverted = 1.0;
    var convertedAmount = 1.0 * toRate / fromRate;
    var reConvertedAmount = 1.0 * fromRate / toRate;

    var numberFormatFrom = NumberFormat.simpleCurrency(
      name: fromCurrency.id.toUpperCase(),
      locale: Get.context?.l10n.localeName,
    );
    var numberFormatRe = NumberFormat.simpleCurrency(
      name: fromCurrency.id.toUpperCase(),
      locale: Get.context?.l10n.localeName,
    );
    var numberFormatTo = NumberFormat.simpleCurrency(
      name: toCurrency.id.toUpperCase(),
      locale: Get.context?.l10n.localeName,
    );

    String amountStr = numberFormatTo.format(convertedAmount);
    String reAmountStr = numberFormatRe.format(reConvertedAmount);
    String inputStr = numberFormatFrom.format(inputConverted);
    String inputStrRe = numberFormatTo.format(inputConverted);

    var priceString = '$inputStr ➜ $amountStr';
    var priceReString = '$inputStrRe ➜ $reAmountStr';

    await Future.wait([
      HomeWidget.saveWidgetData('price_string', priceString),
      HomeWidget.saveWidgetData('price_restring', priceReString),
      HomeWidget.saveWidgetData(
        'price_datum',
        timestampToString(latestTimestamp.value),
      ),
    ]);
    if (GetPlatform.isIOS) {
      var iosRes = await HomeWidget.updateWidget(iOSName: 'ParenW');
      logMessage('iOS Widgets Updated: $iosRes');
    } else if (GetPlatform.isAndroid) {
      var androidRes = await HomeWidget.updateWidget(
        qualifiedAndroidName: 'de.emredev.paren.glance.ParenWReceiver',
      );
      logMessage('Android Widgets Updated: $androidRes');
    }
  }

  void setTheme() {
    Get.changeTheme(
      ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Color(appColor.value)),
        useMaterial3: true,
      ),
    );
  }

  void setLocale(Locale newLocale) {
    Get.updateLocale(newLocale);
  }

  Future<void> initFavorites() async {
    var favoritesJson = await sp.getStringList('favorites') ?? [];
    favorites.value = favoritesJson
        .map((json) => FavoriteConversion.fromJson(jsonDecode(json)))
        .toList();
  }

  Future<void> _saveFavorites() async {
    var favoritesJson = favorites
        .map((fav) => jsonEncode(fav.toJson()))
        .toList();
    await sp.setStringList('favorites', favoritesJson);
  }

  Future<void> toggleFavorite(double amount, String from, String to) async {
    var existing = favorites.firstWhereOrNull(
      (fav) =>
          fav.fromCurrency == from &&
          fav.toCurrency == to &&
          fav.amount == amount,
    );

    if (existing != null) {
      favorites.remove(existing);
    } else {
      var now = DateTime.now();
      var currentRate = convertValue(1.0, fromId: from, toId: to);
      favorites.add(
        FavoriteConversion(
          id: now.millisecondsSinceEpoch.toString(),
          fromCurrency: from,
          toCurrency: to,
          amount: amount,
          timestamp: now,
          exchangeRate: currentRate,
        ),
      );
    }
    await _saveFavorites();
  }

  Future<void> removeFavorite(String id) async {
    favorites.removeWhere((fav) => fav.id == id);
    await _saveFavorites();
  }

  Future<void> clearFavorites() async {
    favorites.clear();
    await _saveFavorites();
  }

  Future<void> reorderFavorites(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= favorites.length) return;
    if (newIndex < 0 || newIndex > favorites.length) return;
    var item = favorites.removeAt(oldIndex);
    favorites.insert(newIndex, item);
    await _saveFavorites();
  }

  Currency currencyById(String id) {
    return currencies.firstWhere(
      (currency) => currency.id == id,
      orElse: () => currencies.first,
    );
  }

  Future<void> initCustomRates() async {
    try {
      var customRatesString = await sp.getString('customRates');
      if (customRatesString != null) {
        Map<String, dynamic> decoded = jsonDecode(customRatesString);
        customRates.value = decoded.map(
          (key, value) =>
              MapEntry(key, double.tryParse(value.toString()) ?? 0.0),
        );
      }
    } catch (e) {
      logError('Error initializing custom rates', error: e);
    }
  }

  Future<void> saveCustomRates() async {
    await sp.setString('customRates', jsonEncode(customRates));
  }

  bool hasCustomRate(String fromId, String toId) {
    return customRates.containsKey(
          '${fromId.toLowerCase()}_${toId.toLowerCase()}',
        ) ||
        customRates.containsKey(
          '${toId.toLowerCase()}_${fromId.toLowerCase()}',
        );
  }

  double? getCustomRate(String fromId, String toId) {
    var key = '${fromId.toLowerCase()}_${toId.toLowerCase()}';
    if (customRates.containsKey(key)) {
      return customRates[key];
    }
    var revKey = '${toId.toLowerCase()}_${fromId.toLowerCase()}';
    if (customRates.containsKey(revKey)) {
      var val = customRates[revKey];
      if (val != null && val != 0.0) {
        return 1.0 / val;
      }
    }
    return null;
  }

  Future<void> setCustomRate(String fromId, String toId, double rate) async {
    var key = '${fromId.toLowerCase()}_${toId.toLowerCase()}';
    var revKey = '${toId.toLowerCase()}_${fromId.toLowerCase()}';
    customRates.remove(revKey);
    customRates[key] = rate;
    await saveCustomRates();
    updateWidgetData();
  }

  Future<void> removeCustomRate(String fromId, String toId) async {
    var key = '${fromId.toLowerCase()}_${toId.toLowerCase()}';
    var revKey = '${toId.toLowerCase()}_${fromId.toLowerCase()}';
    customRates.remove(key);
    customRates.remove(revKey);
    await saveCustomRates();
    updateWidgetData();
  }

  double convertValue(
    double amount, {
    required String fromId,
    required String toId,
  }) {
    var customRate = getCustomRate(fromId, toId);
    if (customRate != null) {
      return amount * customRate;
    }
    var from = currencyById(fromId);
    var to = currencyById(toId);
    return amount * to.rate / from.rate;
  }

  Future<void> initSheets() async {
    var sheetsJson = await sp.getStringList('sheets') ?? [];
    sheets.value = sheetsJson
        .map((json) => Sheet.fromJson(jsonDecode(json)))
        .toList();
  }

  Future<void> _saveSheets() async {
    var sheetsJson = sheets.map((sheet) => jsonEncode(sheet.toJson())).toList();
    await sp.setStringList('sheets', sheetsJson);
  }

  Future<void> addSheet(Sheet sheet) async {
    sheets.add(sheet);
    await _saveSheets();
  }

  Future<void> removeSheet(String id) async {
    sheets.removeWhere((sheet) => sheet.id == id);
    await _saveSheets();
  }

  Future<void> updateSheet(Sheet updatedSheet) async {
    var index = sheets.indexWhere((sheet) => sheet.id == updatedSheet.id);
    if (index != -1) {
      sheets[index] = updatedSheet;
      await _saveSheets();
    }
  }

  Future<void> reorderSheets(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= sheets.length) return;
    if (newIndex < 0 || newIndex > sheets.length) return;
    var item = sheets.removeAt(oldIndex);
    sheets.insert(newIndex, item);
    await _saveSheets();
  }

  Future<void> clearSheets() async {
    sheets.clear();
    await _saveSheets();
  }

  Future<void> addSheetEntry(String sheetId, SheetEntry entry) async {
    var sheetIndex = sheets.indexWhere((sheet) => sheet.id == sheetId);
    if (sheetIndex != -1) {
      var sheet = sheets[sheetIndex];
      var entryToAdd = entry.exchangeRate == null
          ? SheetEntry(
              id: entry.id,
              name: entry.name,
              createdAt: entry.createdAt,
              updatedAt: entry.updatedAt,
              amount: entry.amount,
              category: entry.category,
              exchangeRate: convertValue(
                1.0,
                fromId: sheet.fromCurrency,
                toId: sheet.toCurrency,
              ),
            )
          : entry;
      var updatedEntries = List<SheetEntry>.from(sheet.entries)
        ..add(entryToAdd);
      var updatedSheet = Sheet(
        id: sheet.id,
        name: sheet.name,
        fromCurrency: sheet.fromCurrency,
        toCurrency: sheet.toCurrency,
        createdAt: sheet.createdAt,
        updatedAt: DateTime.now(),
        entries: updatedEntries,
      );
      sheets[sheetIndex] = updatedSheet;
      await _saveSheets();
    }
  }

  Future<void> removeSheetEntry(String sheetId, String entryId) async {
    var sheetIndex = sheets.indexWhere((sheet) => sheet.id == sheetId);
    if (sheetIndex != -1) {
      var sheet = sheets[sheetIndex];
      var updatedEntries = sheet.entries
          .where((entry) => entry.id != entryId)
          .toList();
      var updatedSheet = Sheet(
        id: sheet.id,
        name: sheet.name,
        fromCurrency: sheet.fromCurrency,
        toCurrency: sheet.toCurrency,
        createdAt: sheet.createdAt,
        updatedAt: DateTime.now(),
        entries: updatedEntries,
      );
      sheets[sheetIndex] = updatedSheet;
      await _saveSheets();
    }
  }

  Future<void> updateSheetEntry(String sheetId, SheetEntry updatedEntry) async {
    var sheetIndex = sheets.indexWhere((sheet) => sheet.id == sheetId);
    if (sheetIndex != -1) {
      var sheet = sheets[sheetIndex];
      var entryIndex = sheet.entries.indexWhere(
        (entry) => entry.id == updatedEntry.id,
      );
      if (entryIndex != -1) {
        var updatedEntries = List<SheetEntry>.from(sheet.entries);
        updatedEntries[entryIndex] = updatedEntry;
        var updatedSheet = Sheet(
          id: sheet.id,
          name: sheet.name,
          fromCurrency: sheet.fromCurrency,
          toCurrency: sheet.toCurrency,
          createdAt: sheet.createdAt,
          updatedAt: DateTime.now(),
          entries: updatedEntries,
        );
        sheets[sheetIndex] = updatedSheet;
        await _saveSheets();
      }
    }
  }

  Future<void> clearSheetEntries(String sheetId) async {
    var sheetIndex = sheets.indexWhere((sheet) => sheet.id == sheetId);
    if (sheetIndex != -1) {
      var sheet = sheets[sheetIndex];
      var updatedSheet = Sheet(
        id: sheet.id,
        name: sheet.name,
        fromCurrency: sheet.fromCurrency,
        toCurrency: sheet.toCurrency,
        createdAt: sheet.createdAt,
        updatedAt: DateTime.now(),
        entries: [],
      );
      sheets[sheetIndex] = updatedSheet;
      await _saveSheets();
    }
  }
}
