import '../../i18n/app_strings.dart';

/// Short keys passed to the bundled WebView frontend mapped to `AppStrings`
/// keys. Keeping the mapping in one place lets tests verify that every label
/// used by `assets/reader/reader.js` is localized in both languages.
const Map<String, String> webReaderUiLabelKeys = {
  'loading': 'reader.loading',
  'loadingChapter': 'reader.loadingChapter',
  'renderFailed': 'reader.renderFailed',
  'loadChapterFailed': 'reader.loadChapterFailed',
  'loadBookFailed': 'reader.loadBookFailed',
  'noChapters': 'reader.noChapters',
  'bookPages': 'reader.bookPages',
  'searchPlaceholder': 'reader.searchPlaceholder',
  'searchResultsLabel': 'reader.searchResultsLabel',
  'searching': 'reader.searching',
  'searchFound': 'reader.searchFound',
  'searchNoResults': 'reader.searchNoResults',
  'searchFailed': 'reader.searchFailed',
  'searchHits': 'reader.searchHits',
  'searchTitleMatch': 'reader.searchTitleMatch',
  'closeContents': 'reader.closeContents',
  'openContents': 'reader.openContents',
  'tocLabel': 'reader.bookToc',
  'bookPagerLabel': 'reader.bookPagerLabel',
  'previousChapter': 'reader.previousChapter',
  'nextChapter': 'reader.nextChapter',
  'missingChapterTitle': 'reader.missingChapterTitle',
  'missingChapterBody': 'reader.missingChapterBody',
  'missingRouteTitle': 'reader.missingRouteTitle',
  'missingRouteBody': 'reader.missingRouteBody',
  'missingPathLabel': 'reader.missingPathLabel',
  'retry': 'reader.retry',
  'embedContent': 'reader.embedContent',
  'embedContentPrefix': 'reader.embedContentPrefix',
  'mermaidRendering': 'reader.mermaidRendering',
  'mermaidDiagram': 'reader.mermaidDiagram',
  'mermaidRenderFailed': 'reader.mermaidRenderFailed',
  'mermaidLoadFailed': 'reader.mermaidLoadFailed',
  'mermaidNoRender': 'reader.mermaidNoRender',
  'mermaidLoadError': 'reader.mermaidLoadError',
  'mermaidTooLarge': 'reader.mermaidTooLarge',
  'copySource': 'reader.copySource',
  'copy': 'reader.copy',
  'copyMermaidSource': 'reader.copyMermaidSource',
  'copyCode': 'reader.copyCode',
  'copied': 'reader.copied',
  'alertNote': 'reader.alertNote',
  'alertTip': 'reader.alertTip',
  'alertImportant': 'reader.alertImportant',
  'alertWarning': 'reader.alertWarning',
  'alertCaution': 'reader.alertCaution',
  'selectionActions': 'reader.selectionActions',
  'selectionActionLabel': 'reader.selectionActionLabel',
  'highlight': 'reader.highlight',
  'note': 'reader.note',
  'translate': 'reader.translate',
  'returnToReference': 'reader.returnToReference',
  'returnToReferenceLabel': 'reader.returnToReferenceLabel',
  'footnoteLabel': 'reader.footnoteLabel',
  'chapterNavLabel': 'reader.chapterNavLabel',
  'coverAlt': 'reader.coverAlt',
  'imageLoadFailedTitle': 'reader.imageLoadFailedTitle',
  'imageUnavailable': 'reader.imageUnavailable',
  'imageUnavailableNamed': 'reader.imageUnavailableNamed',
  'imageUnavailableHint': 'reader.imageUnavailableHint',
  'retrying': 'reader.retrying',
  'reloading': 'reader.reloading',
  'imageStillFailed': 'reader.imageStillFailed',
  'markdownParseFailed': 'reader.markdownParseFailed',
  'noteLoadFailed': 'reader.noteLoadFailed',
};

/// Localized labels passed to the bundled WebView frontend (notes and Pages
/// book sites) so its chrome, placeholders and errors follow the app language.
Map<String, String> webReaderUiLabels(AppStrings strings) => {
  for (final entry in webReaderUiLabelKeys.entries)
    entry.key: strings.get(entry.value),
};

/// BCP 47 tag written to the WebView `<html lang>` attribute and `ui.js`.
String webReaderLangTag(AppStrings strings) => strings.locale.toLanguageTag();
