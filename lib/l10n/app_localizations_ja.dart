// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get startupStorageError =>
      '保存データを開けませんでした。空き容量とアプリのアクセス権限を確認してから、もう一度お試しください。';

  @override
  String get navCharacter => 'キャラクター';

  @override
  String get navChat => 'チャット';

  @override
  String get navSettings => '設定';

  @override
  String get commonConfirm => 'OK';

  @override
  String get commonCancel => 'キャンセル';

  @override
  String get commonDelete => '削除';

  @override
  String get commonEdit => '編集';

  @override
  String get commonMore => 'もっと見る';

  @override
  String get commonSave => '保存';

  @override
  String get risuActionFailed => 'このカードの操作には対応していません。';

  @override
  String get risuMediaFailed => 'メディアを再生できません。';

  @override
  String get risuPlay => '再生';

  @override
  String get risuPause => '一時停止';

  @override
  String get promptLogPaste => 'ログを貼り付け';

  @override
  String get promptCopyMain => 'メインから取り込む';

  @override
  String get promptCopyPick => 'メインプロンプトを選択';

  @override
  String get promptCopyHelp =>
      '項目にチェックを入れると元の選択肢が表示されます。同じ項目内で連動する文面が一緒に変わり、両言語の本文がコピーされます。';

  @override
  String get promptCopySummaryHelp =>
      '項目をチェックし、その下で条件を選んでください。メインの使用言語でコピーします。';

  @override
  String get promptCopyEmpty => '取り込める項目がありません。別のプロンプトを選んでください。';

  @override
  String get promptCopyNoBody => 'この選択には本文がないため除外されます。';

  @override
  String get promptCopyIf => 'IF 条件';

  @override
  String get promptCopyFragment => '取り込む文面';

  @override
  String get promptCopyOmit => '文面を除外';

  @override
  String get promptCopyExpand => '未選択の条件は原文のままです。タップして原文を表示';

  @override
  String get promptCopyKeep => '原文を保持';

  @override
  String get promptCopyTrue => '真';

  @override
  String get promptCopyFalse => '偽';

  @override
  String get promptLogHint =>
      'リクエストの JSON または System、User、Assistant で区切ったログを貼り付けてください。';

  @override
  String get promptLogInvalid => 'メッセージが見つかりません。役割と本文を確認してください。';

  @override
  String get promptLogSkipped => '空のメッセージや画像、ツール呼び出しなどの非対応部分を除きました。';

  @override
  String get promptLogKeep => '出力形式は末尾に配置されます。後で移動や編集ができます。';

  @override
  String get promptLogFormat => '出力形式';

  @override
  String get promptLogOverwrite => '上書き';

  @override
  String get promptLogConfirm =>
      'このタブの母語と英語の本文を置き換えますか？出力形式とチャット履歴項目は残ります。保存するまで反映されません。';

  @override
  String get promptLogSummaryConfirm =>
      '要約の指示を置き換えますか？要約対象と出力形式は残り、要約設定画面を閉じると保存されます。';

  @override
  String get promptLogAppend => '追加';

  @override
  String get promptLogInsert => 'ここで分割';

  @override
  String get promptLogPlain => 'テキストのまま貼り付け';

  @override
  String promptLogCount(int count) {
    return '$count 件選択中';
  }

  @override
  String get promptLogFailed => '取り込めませんでした。元の内容は保持されています。';

  @override
  String get promptLogDuplicate => '選択されたのは保持済みの出力形式だけです。';

  @override
  String get commonRetry => '再試行';

  @override
  String get commonClose => '閉じる';

  @override
  String get commonCopy => 'コピー';

  @override
  String get commonModify => '修正';

  @override
  String get commonCopyItem => 'コピー';

  @override
  String get commonExport => 'エクスポート';

  @override
  String get commonReset => 'リセット';

  @override
  String get commonDefault => 'デフォルト';

  @override
  String get commonLabelName => '名前';

  @override
  String get commonNumberHint => '数字を入力';

  @override
  String get commonAddItem => '項目を追加';

  @override
  String get commonAddFolder => 'フォルダを追加';

  @override
  String get commonEmptyList => '項目がありません';

  @override
  String get commonDeleteConfirmTitle => '削除の確認';

  @override
  String commonDeleteConfirmContent(String itemName) {
    return '$itemNameを削除しますか？';
  }

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsSectionGeneral => '一般';

  @override
  String get settingsSectionChat => 'チャット';

  @override
  String get settingsSectionData => 'データ';

  @override
  String get settingsSectionEtc => 'その他';

  @override
  String get settingsSectionInfo => '情報';

  @override
  String get settingsTheme => 'テーマ';

  @override
  String get settingsThemeSystem => 'システム設定';

  @override
  String get settingsThemeLight => 'ライトモード';

  @override
  String get settingsThemeDark => 'ダークモード';

  @override
  String get settingsThemeColor => 'テーマカラー';

  @override
  String get settingsThemeColorDefault => 'デフォルト';

  @override
  String get settingsLanguage => 'アプリ言語';

  @override
  String get settingsLanguageSystem => 'システム設定';

  @override
  String get settingsAiResponseLanguage => 'AI応答言語';

  @override
  String get settingsAiResponseLanguageAuto => 'アプリ言語と同じ';

  @override
  String get settingsBackgroundImage => '背景画像';

  @override
  String get settingsSendOnEnter => 'Enterで送信';

  @override
  String get settingsSendOnShiftEnter => 'Shift+Enterで送信';

  @override
  String get settingsSoundOnAiReply => 'AI返信サウンド通知';

  @override
  String get settingsReplyVolume => '通知音量';

  @override
  String get settingsReplyStrength => '振動の強さ';

  @override
  String get settingsReplyDuration => '振動の長さ';

  @override
  String get settingsPreviewSound => '通知音を試す';

  @override
  String get settingsPreviewVibration => '振動を試す';

  @override
  String get settingsVibrationDefault => '端末の既定値';

  @override
  String get settingsResetVibration => '端末の既定の振動に戻す';

  @override
  String get settingsVibrationDurationHint => 'この端末では振動の長さのみ調整できます。';

  @override
  String get settingsVibrationFixedHint => 'この端末では0%を超えると既定の強さで振動します。';

  @override
  String get settingsVibrationUnavailable => 'この端末では振動を利用できません。';

  @override
  String get settingsPreviewSoundFailed => '通知音を再生できませんでした。';

  @override
  String get settingsPreviewVibrationFailed => '振動を開始できませんでした。';

  @override
  String get settingsVibrateOnAiReply => 'AI返信バイブ通知';

  @override
  String get languageKorean => '한국어';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageJapanese => '日本語';

  @override
  String get settingsApiKey => 'APIキー登録';

  @override
  String get settingsChatModel => 'チャットモデル';

  @override
  String get settingsContextPdf => '長い会話をPDFで送信';

  @override
  String get settingsContextPdfDescription =>
      '3万トークンを超えると、要約と会話履歴をPDFで送ってトークンを節約します（Gemini専用）';

  @override
  String get settingsTokenizer => 'トークナイザー';

  @override
  String get settingsChatPrompt => 'チャットプロンプト';

  @override
  String get settingsAuxiliaryPrompts => '補助プロンプト';

  @override
  String get settingsAuxiliaryPromptsSubtitle =>
      'エージェント、要約、SNS などのメッセージの役割と本文を編集';

  @override
  String get settingsAutoSummary => '自動要約';

  @override
  String get settingsAutoSummarySubtitle => 'グローバル自動要約設定';

  @override
  String get auxSectionCharacter => 'キャラクター生成と管理';

  @override
  String get auxSectionPromptManagement => 'プロンプト管理';

  @override
  String get auxSectionAutoSummary => '自動要約';

  @override
  String get auxSectionChatContent => 'チャット補助コンテンツ';

  @override
  String get auxPromptFlanAgentTitle => 'Flan エージェントプロンプト';

  @override
  String get auxPromptFlanAgentSubtitle => 'キャラクタータブのキャラ生成用プロンプト';

  @override
  String get auxPromptChatTranslationTitle => 'チャットプロンプト翻訳';

  @override
  String get auxPromptChatTranslationSubtitle => 'チャットプロンプトを英語に翻訳する際の指示';

  @override
  String get auxPromptDefaultSummaryTitle => '基本要約';

  @override
  String get auxPromptDefaultSummarySubtitle => 'グローバル自動要約設定';

  @override
  String get auxPromptAgentSummaryTitle => 'エージェント要約';

  @override
  String get auxPromptAgentSummarySubtitle => '設定集（キャラ／場所／出来事）の自動抽出プロンプト';

  @override
  String get auxPromptSnsTitle => 'SNS';

  @override
  String get auxPromptSnsSubtitle => 'コミュニティ生成 · 投稿返信 · コメント返信';

  @override
  String get auxPromptDiaryTitle => '日記';

  @override
  String get auxPromptDiarySubtitle => '日記の自動生成プロンプト';

  @override
  String get auxPromptNewsTitle => 'ニュース';

  @override
  String get auxPromptNewsSubtitle => 'ニュース記事・イベント生成プロンプト';

  @override
  String get auxTabSnsGenerate => '生成';

  @override
  String get auxTabSnsPostReplies => '投稿返信';

  @override
  String get auxTabSnsCommentReplies => 'コメント返信';

  @override
  String get auxTabNewsGenerate => '記事';

  @override
  String get auxTabNewsEventGenerate => 'イベント';

  @override
  String get auxAddMessage => 'メッセージを追加';

  @override
  String get auxMessageHelp =>
      'System は一つの指示にまとめられます。User と Assistant は記載した順に実際の入力の前に追加されます。';

  @override
  String get auxMoveUp => '上へ移動';

  @override
  String get auxMoveDown => '下へ移動';

  @override
  String get auxDeleteMessageConfirm => 'このメッセージの自国語と英語の内容を両方削除しますか？';

  @override
  String get auxPromptLoadError => 'プロンプトを読み込めませんでした。';

  @override
  String get nextInvalidGeneration => '保存できる内容がありません。';

  @override
  String get snsDraftFailed => '下書きを保存できませんでした。';

  @override
  String get newsPending => '保存待ちの記事があります。失敗した段階から再試行してください。';

  @override
  String get auxPreview => '送信プレビュー';

  @override
  String get auxPreviewHelp =>
      '編集中の内容と下の入力例を組み合わせます。テスト時は選択したモデルに送信され、料金が発生する場合があります。投稿や会話には反映しません。';

  @override
  String get auxPreviewInput => '入力例';

  @override
  String get auxPreviewRun => 'テスト実行';

  @override
  String get auxPreviewResult => 'テスト結果';

  @override
  String get auxPreviewTokens => '推定トークン数';

  @override
  String get auxPreviewBlank => '空のメッセージを除外';

  @override
  String get auxPreviewUnknown => '未設定または未対応の変数';

  @override
  String get auxPreviewMissing => '使用するモデルを確認してください。';

  @override
  String get auxPreviewFailed => 'リクエストに失敗しました。モデルと API 設定を確認してください。';

  @override
  String get auxPreviewNative => '英語が空のため自国語を使用';

  @override
  String get auxPreviewMood => 'コミュニティの雰囲気';

  @override
  String get auxSharedPreset => '共通プリセット';

  @override
  String get auxSharedLocal => '個別の本文を使用';

  @override
  String get auxSharedCreate => '共通プリセットを作成';

  @override
  String get auxSharedEdit => '共通の本文を編集';

  @override
  String get auxSharedFormat => 'この機能の出力形式';

  @override
  String get auxSharedHelp => '同じプリセットを使うすべての機能に本文の変更が反映されます。出力形式は機能ごとに編集できます。';

  @override
  String get auxSharedSlot => '形式を挿入';

  @override
  String get auxSharedSlotHelp => '機能ごとの出力形式を入れたい位置に、各言語で一度だけマーカーを置いてください。';

  @override
  String get auxSharedInvalid => '各言語の形式マーカーは一つだけにしてください。英語欄が空の場合は元の本文を使います。';

  @override
  String get auxSharedInvalidFormat => 'マーカーを含めずに出力形式を入力してください。';

  @override
  String get auxSharedInUse => '使用中のプリセットです。先に各機能で連携を解除してください。';

  @override
  String get auxSharedMissing => '共通プリセットが見つからないため、個別の本文を使用します。';

  @override
  String get auxSharedName => '共通プリセット名';

  @override
  String get auxSnsCharacter => 'このキャラクターのSNSプロンプト';

  @override
  String get auxSnsFeed => '投稿の生成';

  @override
  String get auxSnsManage => 'SNSプロンプトを編集';

  @override
  String get auxPreset => 'プリセット';

  @override
  String get auxBase => '基本プロンプト';

  @override
  String get auxPresetSaveAs => '編集中の内容を新規保存';

  @override
  String get auxPresetSelect => '全体に適用';

  @override
  String get auxPresetCharacters => 'キャラクター別に設定';

  @override
  String get auxPresetInherit => '共通設定に従う';

  @override
  String get auxPresetRename => '名前を変更';

  @override
  String get auxPresetNameError => '空欄または重複する名前です。';

  @override
  String get auxPresetNoCharacter => 'キャラクターがありません。';

  @override
  String get auxPresetGeneration => '生成設定';

  @override
  String get auxPresetTemperature => '温度 (0～2)';

  @override
  String get auxPresetLimit => '最大出力トークン';

  @override
  String get auxPresetModel => 'モデル';

  @override
  String get auxPresetInvalid => '温度は0～2、トークン上限は正の整数を入力してください。';

  @override
  String get auxPresetImport => 'JSONから新規プリセットを読み込む';

  @override
  String get auxPresetExport => '編集中の内容をJSONで書き出す';

  @override
  String get auxPresetBadFile => 'この機能用のプリセットファイルか確認してください。';

  @override
  String get auxPresetInherited => '機能設定を使用';

  @override
  String get auxPresetAssignmentHelp => '未指定の場合は共通設定を使用します。';

  @override
  String get auxHistory => '履歴と比較';

  @override
  String get auxBuiltin => '組み込みの初期値';

  @override
  String get auxRevision => '比較対象';

  @override
  String get auxCurrent => '現在の編集内容';

  @override
  String get auxRestore => 'このバージョンを復元';

  @override
  String get auxRestoreConfirm => '選択した内容で保存します。保存済みの内容は履歴に残ります。未保存の変更は失われます。';

  @override
  String get auxNoDifference => '差分はありません。';

  @override
  String get auxHistoryHint => '各プリセットの変更履歴を直近30件まで保存します。';

  @override
  String get auxVersionRemoved => 'メッセージなし';

  @override
  String get aiRequests => 'AIリクエスト管理';

  @override
  String get aiRequestsHelp => 'リクエストの停止と機能別の使用状況';

  @override
  String get generationRetryHint => '別の画面を表示中に生成に失敗しました。';

  @override
  String get generationPreparing => 'リクエストを準備中';

  @override
  String get generationSaving => '結果を保存中';

  @override
  String get generationRestoreBusy => '生成を完了または停止してから復元してください。';

  @override
  String get generationNotificationHint => 'チャットの返信やSNS・ニュース・日記の生成完了をお知らせします。';

  @override
  String get aiRequestStop => '生成を停止';

  @override
  String get aiRequestStopped => '生成を停止しました。';

  @override
  String get aiRequestsRunning => '進行中';

  @override
  String get aiRequestsEmpty => '進行中のリクエストはありません。';

  @override
  String get aiRequestsUsage => '機能別の使用状況';

  @override
  String get aiRequestsCount => 'リクエスト数';

  @override
  String get aiRequestsMean => '平均応答時間';

  @override
  String get aiRequestsNote =>
      '端末に残っているリクエスト記録に基づきます。出力には推論トークンを含みます。登録単価で費用を推定し、不明な値を除外します。';

  @override
  String get aiRequestFailures => '失敗';

  @override
  String get aiRequestsPartial => '一部のデータのみ';

  @override
  String get aiRequestStopNote => '停止したリクエストにも料金が発生する場合があります。';

  @override
  String get branchTree => 'チャットの分岐ツリー';

  @override
  String get branchRoot => '開始チャット';

  @override
  String get branchCurrent => '現在のチャット';

  @override
  String get branchFrom => '分岐位置';

  @override
  String get branchSourceGone => '元のメッセージは削除済み';

  @override
  String get branchDetached => '元のチャットなし';

  @override
  String get branchLeave => '未送信の入力を破棄して移動しますか？';

  @override
  String get branchExpand => '分岐を展開';

  @override
  String get branchCollapse => '分岐を折りたたむ';

  @override
  String get branchDepth => '階層';

  @override
  String get auxLanguageNative => '自国語';

  @override
  String get auxLanguageEnglish => '英語';

  @override
  String get auxUseEnglish => '英語プロンプトを使用';

  @override
  String get auxTranslateButton => '自国語 → 英語に翻訳';

  @override
  String get auxTranslating => '翻訳中...';

  @override
  String get auxTranslateSuccess => '翻訳が完了しました';

  @override
  String auxTranslateFailed(String error) {
    return '翻訳失敗: $error';
  }

  @override
  String get auxResetToDefaults => '既定値に戻す';

  @override
  String get auxResetConfirmTitle => '既定値に戻す';

  @override
  String get auxResetConfirmContent => 'このプロンプトの編集内容を破棄し、既定値に戻します。続行しますか？';

  @override
  String get auxResetAllTitle => '全体初期化';

  @override
  String get auxResetAllContent => 'すべての補助プロンプトの編集内容を破棄し、既定値に戻します。続行しますか？';

  @override
  String get auxResetAllSuccess => 'すべての補助プロンプトを初期化しました';

  @override
  String get auxSaveSuccess => '保存しました';

  @override
  String auxSaveFailed(String error) {
    return '保存失敗: $error';
  }

  @override
  String get auxUnsavedChangesTitle => '未保存の変更';

  @override
  String get auxUnsavedChangesContent => '未保存の変更があります。保存せずに離れますか？';

  @override
  String get auxDiscardChanges => '破棄';

  @override
  String get settingsBackup => 'バックアップと復元';

  @override
  String get settingsBackupSubtitle => 'データのエクスポート／インポート';

  @override
  String get settingsStatistics => '統計';

  @override
  String get settingsStatisticsSubtitle => '日付別モデル使用量とコスト';

  @override
  String get settingsLog => 'ログ';

  @override
  String get settingsLogSubtitle => 'APIリクエスト／レスポンスログの確認';

  @override
  String get settingsTutorial => '初期設定をやり直す';

  @override
  String get settingsTutorialSubtitle => 'APIキー登録とモデル設定のチュートリアル';

  @override
  String get settingsAppInfo => 'アプリ情報';

  @override
  String get playUpdateCheck => 'アップデートを確認';

  @override
  String get playUpdateChecking => 'Google Play でアップデートを確認しています。';

  @override
  String get playUpdateCurrent => '最新バージョンを使用しています。';

  @override
  String get playUpdateAvailable => 'Flan の新しいバージョンがあります。';

  @override
  String get playUpdateDownload => '更新';

  @override
  String get playUpdateDownloading => 'ダウンロード中も Flan を使えます。';

  @override
  String get playUpdateReady => '再起動すると新しいバージョンがインストールされます。';

  @override
  String get playUpdateBusy => '生成が終わると再起動できます。';

  @override
  String get playUpdateRestart => '再起動';

  @override
  String get playUpdateInstalling => 'アップデートをインストールしています。';

  @override
  String get playUpdateLater => 'あとで';

  @override
  String get playUpdateFailed => 'アップデートを完了できませんでした。';

  @override
  String get playUpdateUnavailable => 'Google Play でアップデートを確認できませんでした。';

  @override
  String settingsAppInfoSubtitle(String version) {
    return 'バージョン $version';
  }

  @override
  String get settingsTermsOfService => '利用規約';

  @override
  String get settingsPrivacyPolicy => 'プライバシーポリシー';

  @override
  String get settingsAboutDescription => 'AIキャラクターとチャットできるアプリです。';

  @override
  String get characterTitle => 'キャラクター';

  @override
  String characterSelectedCount(int count) {
    return '$count件選択中';
  }

  @override
  String get characterEmptyTitle => 'キャラクターがありません';

  @override
  String get characterEmptySubtitle => '+ ボタンを押して新しいキャラクターを追加しよう';

  @override
  String get characterDeleteSelectedTitle => 'キャラクターを削除';

  @override
  String characterDeleteSelectedContent(int count) {
    return '選択した$count件のキャラクターを削除しますか？関連データもすべて削除されます。';
  }

  @override
  String get characterDeleteOneContent => 'このキャラクターを削除しますか？関連データもすべて削除されます。';

  @override
  String get characterDeletedSelected => '選択したキャラクターを削除しました';

  @override
  String get characterDeleted => 'キャラクターを削除しました';

  @override
  String characterDeleteFailed(String error) {
    return 'キャラクターの削除に失敗しました: $error';
  }

  @override
  String get characterCopied => 'キャラクターをコピーしました';

  @override
  String characterCopyFailed(String error) {
    return 'キャラクターのコピーに失敗しました: $error';
  }

  @override
  String characterLoadFailed(String error) {
    return 'キャラクター一覧の読み込みに失敗しました: $error';
  }

  @override
  String characterReorderFailed(String error) {
    return '並び替えに失敗しました: $error';
  }

  @override
  String get characterImportSuccess => 'キャラクターをインポートしました';

  @override
  String characterImportFailed(String error) {
    return 'インポートに失敗しました: $error';
  }

  @override
  String get characterImport => 'インポート';

  @override
  String get characterViewMode => '表示形式';

  @override
  String get characterViewGrid => 'グリッド';

  @override
  String get characterViewList => 'リスト';

  @override
  String get characterThemeSelect => 'テーマを選択';

  @override
  String get characterFlanAgentTooltip => 'Flan Agent';

  @override
  String get characterAgentHighlightTooltip => 'ここをタップしてキャラクターを作ろう！';

  @override
  String characterSortLabel(String label) {
    return '並び替え: $label';
  }

  @override
  String get characterSortNameAsc => '名前 (昇順)';

  @override
  String get characterSortNameDesc => '名前 (降順)';

  @override
  String get characterSortUpdatedAtAsc => '更新日時 (古い順)';

  @override
  String get characterSortUpdatedAtDesc => '更新日時 (新しい順)';

  @override
  String get characterSortCreatedAtAsc => '作成日時 (古い順)';

  @override
  String get characterSortCreatedAtDesc => '作成日時 (新しい順)';

  @override
  String get characterSortCustom => 'カスタム';

  @override
  String get chatTitle => 'チャット';

  @override
  String chatSelectedCount(int count) {
    return '$count件選択中';
  }

  @override
  String get chatEmptyTitle => 'チャットルームがありません';

  @override
  String get chatEmptySubtitle => 'キャラクターを選んで新しいチャットを始めよう';

  @override
  String get chatNoMessages => 'メッセージがありません';

  @override
  String get chatSortMethod => '並び替え';

  @override
  String get chatSortRecent => '最近の更新順';

  @override
  String get chatSortName => '名前順';

  @override
  String get chatSortMessageCount => 'メッセージ数';

  @override
  String get chatRoomDeleteTitle => 'チャットを削除';

  @override
  String chatRoomDeleteSelectedContent(int count) {
    return '選択した$count件のチャットを削除しますか？\nすべてのメッセージが削除されます。';
  }

  @override
  String chatRoomDeleteOneContent(String name) {
    return '\'$name\' を削除しますか？\nすべてのメッセージが削除されます。';
  }

  @override
  String get chatRoomDeletedSelected => '選択したチャットを削除しました';

  @override
  String get chatRoomDeleted => 'チャットを削除しました';

  @override
  String get chatRoomDeleteFailed => 'チャットの削除に失敗しました';

  @override
  String get chatRoomRenameTitle => 'チャット名を変更';

  @override
  String get chatRoomRenameHint => 'チャット名';

  @override
  String get chatRoomRenameFailed => 'チャット名の変更に失敗しました';

  @override
  String get chatDateToday => '今日';

  @override
  String get chatDateYesterday => '昨日';

  @override
  String chatDateDaysAgo(int days) {
    return '$days日前';
  }

  @override
  String chatDateWeeksAgo(int weeks) {
    return '$weeks週間前';
  }

  @override
  String chatDateMonthsAgo(int months) {
    return '$monthsヶ月前';
  }

  @override
  String chatDateYearsAgo(int years) {
    return '$years年前';
  }

  @override
  String get tutorialSaveAndNext => '保存して次へ';

  @override
  String get tutorialSetupFailed => '設定を保存できませんでした。もう一度お試しください。';

  @override
  String get tutorialPrevious => '戻る';

  @override
  String get tutorialNext => '次へ';

  @override
  String get tutorialStart => 'はじめる';

  @override
  String tutorialStep(int step) {
    return 'STEP $step';
  }

  @override
  String get tutorialWelcomeTitle => 'Flanへようこそ';

  @override
  String get tutorialWelcomeBody => 'AIキャラクターと会話して、自分だけの世界を作ろう。\n簡単な初期設定を行います。';

  @override
  String get tutorialApiKeyTitle => 'APIキー登録';

  @override
  String get tutorialApiKeyDesc =>
      'AIモデルを使うにはAPIキーが必要です。\n使うサービスを選んでキーを登録してください。';

  @override
  String get tutorialApiKeyHint => 'APIキーを入力してください';

  @override
  String get tutorialApiKeyEmpty => 'APIキーを入力してください';

  @override
  String tutorialApiKeySaved(String provider) {
    return '$provider APIキーを保存しました';
  }

  @override
  String get tutorialVertexSaved => 'Gemini Enterpriseサービスアカウントを登録しました';

  @override
  String tutorialApiKeySaveFailed(String error) {
    return 'APIキーの保存に失敗しました: $error';
  }

  @override
  String get tutorialVertexImport => 'サービスアカウントJSONをインポート';

  @override
  String get tutorialVertexValidationFailed => 'サービスアカウントの検証に失敗しました';

  @override
  String tutorialJsonReadFailed(String error) {
    return 'JSONファイルの読み込みに失敗しました: $error';
  }

  @override
  String get tutorialReRegister => '再登録';

  @override
  String get tutorialReInput => '再入力';

  @override
  String get tutorialModelTitle => 'モデル設定';

  @override
  String get tutorialModelDesc => 'チャットと補助機能に使うAIモデルを選んでください。';

  @override
  String get tutorialMainModel => 'メインモデル';

  @override
  String get tutorialSubModel => 'サブモデル';

  @override
  String get tutorialMainDescGemini => 'チャットに使うモデルです。Gemini 3.1 Pro推奨。';

  @override
  String get tutorialSubDescGemini => '要約・SNS・ニュースなどに使います。Gemini 3 Flash推奨。';

  @override
  String get tutorialMainDescOpenai => 'チャットに使うモデルです。GPT-5.4推奨。';

  @override
  String get tutorialSubDescOpenai => '要約・SNS・ニュースなどに使います。GPT-5.4 Mini推奨。';

  @override
  String get tutorialMainDescAnthropic => 'チャットに使うモデルです。Claude Sonnet 4.6推奨。';

  @override
  String get tutorialSubDescAnthropic =>
      '要約・SNS・ニュースなどに使います。Claude Haiku 4.5推奨。';

  @override
  String get tutorialModelRecommended => 'おすすめ';

  @override
  String get tutorialCompleteTitle => '設定が完了しました！';

  @override
  String get tutorialCompleteSubtitle => 'キャラクターを作ってみましょう';

  @override
  String get tutorialAgentBoxTitle => 'Flan Agent';

  @override
  String get tutorialAgentBoxSubtitle => 'キャラクタータブ上部の光るアイコンをタップしてみて';

  @override
  String get tutorialAgentBoxBody =>
      'Agentに作りたいキャラクターを伝えてみよう！\n「ファンタジー世界のエルフの魔法使いを作って」のように自由にリクエストできます。';

  @override
  String get tutorialHelpGoogleAi => 'Google AI Studio APIキーを取得';

  @override
  String get tutorialHelpVertex => 'Gemini Enterpriseサービスアカウントを設定';

  @override
  String get tutorialHelpOpenai => 'OpenAI APIキーを取得';

  @override
  String get tutorialHelpAnthropic => 'Anthropic APIキーを取得';

  @override
  String get drawerTabInfo => '基本情報';

  @override
  String get drawerTabPersona => 'ペルソナ';

  @override
  String get drawerTabCharacter => 'キャラクター情報';

  @override
  String get drawerTabLorebook => '設定集';

  @override
  String get drawerTabSummary => '要約';

  @override
  String get drawerChatMemo => 'チャットメモ';

  @override
  String get drawerMemoHint => 'メモを入力';

  @override
  String get drawerChatSettings => 'チャット設定';

  @override
  String get drawerModelPreset => 'モデル設定';

  @override
  String get drawerProvider => 'プロバイダー';

  @override
  String get drawerChatModel => 'チャットモデル';

  @override
  String get drawerChatPrompt => 'チャットプロンプト';

  @override
  String get drawerNone => 'なし';

  @override
  String get drawerPromptPreset => 'プロンプトプリセット';

  @override
  String get drawerShowImages => '画像を表示';

  @override
  String get drawerNoName => '名前なし';

  @override
  String get drawerSelectItem => '項目を選択';

  @override
  String get drawerOther => 'その他';

  @override
  String get drawerEnterValue => '値を入力';

  @override
  String get drawerSelectPersona => 'ペルソナを選択';

  @override
  String get drawerCreateNewPersona => '+ 新しいペルソナを作成';

  @override
  String get drawerNewPersona => '新しいペルソナ';

  @override
  String get drawerPersonaName => 'ペルソナ名';

  @override
  String get drawerPersonaDescription => 'ペルソナの説明';

  @override
  String get drawerPersonaDescriptionHint => 'ペルソナの説明を入力';

  @override
  String get drawerCharacter => 'キャラクター';

  @override
  String get drawerCharacterDescriptionHint => 'キャラクター設定を入力';

  @override
  String get drawerLorebookEmpty => '設定集の項目がありません';

  @override
  String get drawerBookNameHint => '設定名';

  @override
  String get drawerBookActivationCondition => '発動条件';

  @override
  String get drawerBookSecondaryKey => 'セカンダリキー';

  @override
  String get drawerBookActivationKey => 'アクティベーションキー';

  @override
  String get drawerBookKeysHint => 'カンマ区切りで入力';

  @override
  String get drawerBookSecondaryKeysHint => 'カンマ区切りで入力 (例: 魔法, 戦闘)';

  @override
  String get drawerBookInsertionOrder => '挿入順';

  @override
  String get drawerBookContent => '内容';

  @override
  String get drawerBookContentHint => '設定内容を入力';

  @override
  String get drawerAutoSummary => '自動要約';

  @override
  String get drawerAgentMode => 'エージェントモード';

  @override
  String get drawerSummaryMessageCount => '要約メッセージ数';

  @override
  String get drawerMessageCountHint => 'メッセージ数';

  @override
  String get drawerAutoSummaryList => '自動要約一覧';

  @override
  String drawerSummaryCount(int count) {
    return '$count件';
  }

  @override
  String get drawerNoSummaries => '自動要約がありません。\n設定から自動要約を有効にしてください。';

  @override
  String get drawerSummaryContentHint => '要約内容';

  @override
  String get drawerGenerating => '生成中...';

  @override
  String get drawerRegenerate => '再生成';

  @override
  String get drawerActive => '有効';

  @override
  String get drawerInactive => '無効';

  @override
  String get drawerNameLabel => '名前';

  @override
  String get drawerNameHint => '名前';

  @override
  String get drawerAddSummaryButton => '現在のメッセージ位置で要約を追加';

  @override
  String get drawerNoMessages => 'メッセージがありません';

  @override
  String get drawerNoNewMessages => '要約する新しいメッセージがありません';

  @override
  String get drawerSummaryAdded => '要約を追加しました。内容を入力してください。';

  @override
  String drawerSummaryAddFailed(String error) {
    return '要約の追加に失敗しました: $error';
  }

  @override
  String get drawerSummaryRegenerated => '要約を再生成しました';

  @override
  String drawerSummaryRegenerateFailed(String error) {
    return '要約の再生成に失敗しました: $error';
  }

  @override
  String get drawerSummaryItemName => 'この要約';

  @override
  String get drawerSummaryDeleted => '要約を削除しました';

  @override
  String drawerSummaryDeleteFailed(String error) {
    return '要約の削除に失敗しました: $error';
  }

  @override
  String drawerAgentEntryEmpty(String type) {
    return '$typeデータがありません。\nチャットを進めると自動的に生成されます。';
  }

  @override
  String drawerAgentEntrySaved(String name) {
    return '$name を保存しました';
  }

  @override
  String drawerAgentEntryDeleted(String name) {
    return '$name を削除しました';
  }

  @override
  String get agentFieldDateRange => '日時';

  @override
  String get agentFieldCharacters => '登場人物';

  @override
  String get agentFieldCharactersList => '登場人物 (カンマ区切り)';

  @override
  String get agentFieldLocations => '場所';

  @override
  String get agentFieldLocationsList => '場所 (カンマ区切り)';

  @override
  String get agentFieldSummary => '要約';

  @override
  String get agentFieldAppearance => '外見';

  @override
  String get agentFieldPersonality => '性格';

  @override
  String get agentFieldPast => '過去';

  @override
  String get agentFieldAbilities => '能力';

  @override
  String get agentFieldStoryActions => '作中の行動';

  @override
  String get agentFieldDialogueStyle => '台詞スタイル';

  @override
  String get agentFieldPossessions => '所持品';

  @override
  String get agentFieldPossessionsList => '所持品 (カンマ区切り)';

  @override
  String get agentFieldParentLocation => '場所';

  @override
  String get agentFieldFeatures => '特徴';

  @override
  String get agentFieldAsciiMap => 'マップ';

  @override
  String get agentFieldRelatedEpisodes => '関連エピソード';

  @override
  String get agentFieldRelatedEpisodesList => '関連エピソード (カンマ区切り)';

  @override
  String get agentFieldKeywords => 'キーワード';

  @override
  String get agentFieldDatetime => '日時';

  @override
  String get agentFieldOverview => '概要';

  @override
  String get agentFieldResult => '結果';

  @override
  String get chatRoomNotFound => 'チャットが見つかりません';

  @override
  String get chatRoomCannotLoad => 'チャットを読み込めません';

  @override
  String chatRoomMessageSendFailed(String error) {
    return 'メッセージの送信に失敗しました: $error';
  }

  @override
  String chatRoomSummaryFailed(String error) {
    return '自動要約中にエラーが発生しました: $error';
  }

  @override
  String get chatRoomMessageItemName => 'このメッセージ';

  @override
  String get chatRoomMessageDeleted => 'メッセージを削除しました';

  @override
  String get chatRoomMessageDeleteFailed => 'メッセージの削除に失敗しました';

  @override
  String get chatRoomMessageEdited => 'メッセージを編集しました';

  @override
  String get chatRoomMessageEditFailed => 'メッセージの編集に失敗しました';

  @override
  String chatRoomMessageRetryFailed(String error) {
    return 'メッセージの再送信に失敗しました: $error';
  }

  @override
  String chatRoomMessageRegenerateFailed(String error) {
    return 'メッセージの再生成に失敗しました: $error';
  }

  @override
  String chatRoomMainModelLoadFailed(String modelId) {
    return 'メインモデル \'$modelId\' を読み込めませんでした。チャットモデル設定で再選択してください。';
  }

  @override
  String chatRoomSubModelLoadFailed(String modelId) {
    return 'サブモデル \'$modelId\' を読み込めませんでした。チャットモデル設定で再選択してください。';
  }

  @override
  String chatRoomCustomModelLoadFailed(String modelId) {
    return 'このチャットルームに指定されたモデル \'$modelId\' を読み込めませんでした。チャットルーム設定でモデルを再選択してください。';
  }

  @override
  String chatRoomPromptLoadFailed(String promptId) {
    return 'チャットプロンプト (id: $promptId) を読み込めませんでした。チャットルーム設定でプロンプトを再選択してください。';
  }

  @override
  String get chatRoomTextSettings => 'ビューアー設定';

  @override
  String get chatRoomBranchTitle => '分岐を作成';

  @override
  String get chatRoomBranchContent => 'このメッセージまでの内容で新しい分岐を作成しますか？';

  @override
  String get chatRoomBranchConfirm => '作成';

  @override
  String get chatRoomBranchCreated => '分岐を作成しました';

  @override
  String get chatRoomBranchFailed => '分岐の作成に失敗しました';

  @override
  String get chatRoomWarningTitle => '注意';

  @override
  String get chatRoomWarningDesc => 'すべてのAI応答は自動生成されており、偏りや不正確な内容を含む場合があります。';

  @override
  String get chatRoomStartSetting => '開始設定';

  @override
  String get chatRoomNoStats => '統計情報がありません';

  @override
  String get chatRoomStatsTitle => '応答統計';

  @override
  String get chatRoomStatModel => 'モデル';

  @override
  String get chatRoomStatInputTokens => '入力トークン';

  @override
  String get chatRoomStatCachedTokens => 'キャッシュトークン';

  @override
  String get chatRoomStatCacheRatio => 'キャッシュ率';

  @override
  String get chatRoomStatOutputTokens => '出力トークン';

  @override
  String get chatRoomStatThoughtTokens => '思考トークン';

  @override
  String get chatRoomStatThoughtRatio => '思考率';

  @override
  String get chatRoomStatTotalTokens => '合計トークン';

  @override
  String get chatRoomStatEstimatedCost => '推定コスト';

  @override
  String get chatRoomMessageSearch => 'メッセージを検索...';

  @override
  String get chatRoomSearchTooltip => '検索';

  @override
  String get chatRoomNewMessages => '新しいメッセージ';

  @override
  String get chatRoomGenerating => '生成中...';

  @override
  String chatRoomRetrying(int attempt) {
    return '再送信中($attempt)...';
  }

  @override
  String get chatRoomWaiting => '応答を待っています...';

  @override
  String get chatRoomSummarizing => '要約中...';

  @override
  String get chatRoomMessageHint => 'メッセージを入力';

  @override
  String get chatRoomDayMon => '月';

  @override
  String get chatRoomDayTue => '火';

  @override
  String get chatRoomDayWed => '水';

  @override
  String get chatRoomDayThu => '木';

  @override
  String get chatRoomDayFri => '金';

  @override
  String get chatRoomDaySat => '土';

  @override
  String get chatRoomDaySun => '日';

  @override
  String get chatRoomDay => '昼';

  @override
  String get chatRoomNight => '夜';

  @override
  String characterEditDataLoadFailed(String error) {
    return 'データの読み込みに失敗しました: $error';
  }

  @override
  String get characterEditDraftFoundTitle => '未保存の下書きが見つかりました';

  @override
  String characterEditDraftFoundContent(String timestamp) {
    return '保存されていない下書きがあります。\n最終編集日時: $timestamp\n\n復元しますか？';
  }

  @override
  String get characterEditDraftConflictHint =>
      '復元した下書きを保存すると、同じ項目に加えた新しい変更が上書きされることがあります。';

  @override
  String get characterEditDiscardDraft => '下書きを削除';

  @override
  String get characterEditDraftLoad => '復元';

  @override
  String get characterEditJustNow => 'たった今';

  @override
  String characterEditMinutesAgo(int minutes) {
    return '$minutes分前';
  }

  @override
  String characterEditHoursAgo(int hours) {
    return '$hours時間前';
  }

  @override
  String characterEditDaysAgo(int days) {
    return '$days日前';
  }

  @override
  String get characterEditNameRequired => 'キャラクター名を入力してください';

  @override
  String get characterEditCreated => 'キャラクターを作成しました';

  @override
  String get characterEditUpdated => 'キャラクターを更新しました';

  @override
  String characterEditSaveFailed(String error) {
    return '保存に失敗しました: $error';
  }

  @override
  String get characterEditTitleNew => 'キャラクターを作成';

  @override
  String get characterEditTitleEdit => 'キャラクターを編集';

  @override
  String get characterEditTabProfile => 'プロフィール';

  @override
  String get characterEditTabCharacter => 'キャラクター設定';

  @override
  String get characterEditTabLorebook => '設定集';

  @override
  String get characterEditTabPersona => 'ペルソナ';

  @override
  String get characterEditTabStartSetting => '開始設定';

  @override
  String get characterEditTabCoverImage => 'カバー画像';

  @override
  String get characterEditTabBackgroundImage => '背景画像';

  @override
  String get characterEditTabAdditionalImage => '追加画像';

  @override
  String get characterEditWorldDateTitle => '世界開始日';

  @override
  String get characterEditWorldDateHelp =>
      'このキャラクターの世界の基準日です。プロンプトの[world_date]キーワードとして使用され、ニュース/SNS生成の基準時刻になります。';

  @override
  String get characterEditWorldDateHint => '日付を選択してください';

  @override
  String get characterEditWorldDateClear => '日付をリセット';

  @override
  String get characterEditSnsHelp => 'このキャラクターのSNS掲示板設定を行います。';

  @override
  String get characterEditSnsBoardNameLabel => '掲示板の名前';

  @override
  String get characterEditSnsBoardMoodLabel => '掲示板の雰囲気';

  @override
  String get characterEditSnsBoardLanguageLabel => '使用言語';

  @override
  String get characterEditSnsBoardHint => '例: 自由掲示板、冒険者広場';

  @override
  String get characterEditSnsToneHint => '例: ユーモラスで親しみやすい雰囲気';

  @override
  String get characterEditSnsLanguageHint => '使用言語 (現在は韓国語のみ対応)';

  @override
  String get characterEditNameLabel => '名前';

  @override
  String get characterEditNameHelpText => 'キャラクターの固有名を入力してください。';

  @override
  String get characterEditNameHintText => 'キャラクターの名前を入力してください。';

  @override
  String get characterEditNicknameLabel => 'ニックネーム';

  @override
  String get characterEditNicknameHelp =>
      'プロンプトのchar変数の代わりに使う呼称です。空白の場合は名前が使われます。';

  @override
  String get characterEditNicknameHint => 'キャラクターのニックネームを入力してください。';

  @override
  String get characterEditTaglineLabel => '一言紹介';

  @override
  String get characterEditTaglineHelp => 'キャラクターを一言で表す文を書いてください。';

  @override
  String get characterEditTaglineHint => 'キャラクターの簡単な紹介を入力してください。';

  @override
  String get characterEditKeywordsLabel => 'キーワード';

  @override
  String get characterEditKeywordsHelp => 'キャラクターを表すキーワードをカンマ(,)区切りで入力してください。';

  @override
  String get characterEditKeywordsHint => '例: ファンタジー, 男性';

  @override
  String get characterEditWorldSetting => '世界観設定';

  @override
  String get characterEditWorldSettingHelp => 'このキャラクターが属する世界観や背景を自由に記述してください。';

  @override
  String get characterEditWorldSettingHint => '世界観設定を入力してください。';

  @override
  String get characterExportFormatTitle => 'エクスポート形式を選択';

  @override
  String get characterExportFlanFormat => 'Flan形式';

  @override
  String get characterExportFlanSubtitle => '画像 + アプリ専用データ';

  @override
  String get characterExportV2Card => 'キャラクターカード v2';

  @override
  String get characterExportV2Subtitle =>
      'PNG — 背景と追加の表紙は除外され、ユーザー画像は通常の素材になります。';

  @override
  String get characterExportV3Card => 'キャラクターカード v3';

  @override
  String characterExportSuccessAndroid(String fileName) {
    return 'エクスポート完了: /storage/emulated/0/Download/$fileName';
  }

  @override
  String characterExportSuccessIos(String path) {
    return 'エクスポート完了: $path';
  }

  @override
  String get characterExportSaveFailed => 'ファイルの保存に失敗しました';

  @override
  String get chatRoomExport => 'エクスポート';

  @override
  String get chatRoomImport => 'チャットをインポート';

  @override
  String get chatRoomExportFormatTitle => 'エクスポート形式を選択';

  @override
  String get chatRoomExportJsonSubtitle => '全データ — 再インポート可能';

  @override
  String get chatRoomExportTxtSubtitle => '読み取り専用テキスト記録';

  @override
  String chatRoomExportSuccessAndroid(String fileName) {
    return 'エクスポート完了: /storage/emulated/0/Download/$fileName';
  }

  @override
  String chatRoomExportSuccess(String path) {
    return 'エクスポート完了: $path';
  }

  @override
  String get chatRoomExportSaveFailed => 'ファイルの保存に失敗しました';

  @override
  String chatRoomExportFailed(String error) {
    return 'チャットルームのエクスポートに失敗しました: $error';
  }

  @override
  String get chatRoomImportSuccess => 'チャットルームを正常にインポートしました';

  @override
  String chatRoomImportFailed(String error) {
    return 'チャットルームのインポートに失敗しました: $error';
  }

  @override
  String get chatRoomImportSelectCharacter => '対象キャラクターを選択';

  @override
  String get chatRoomImportNoCharacters => 'インポート先のキャラクターがありません';

  @override
  String get characterCoverDefault => 'カバー 1';

  @override
  String characterCopyName(String name) {
    return '$name (コピー)';
  }

  @override
  String get autoSummaryTitle => '自動要約';

  @override
  String get autoSummarySaveFailed => '保存に失敗しました';

  @override
  String autoSummaryExportFailed(String error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get autoSummaryResetTitle => 'リセット';

  @override
  String get autoSummaryResetContent => '要約プロンプトを最新のデフォルトに戻しますか？';

  @override
  String get autoSummaryResetConfirm => 'リセット';

  @override
  String get autoSummaryResetSuccess => '要約プロンプトをリセットしました';

  @override
  String autoSummaryResetFailed(String error) {
    return '要約プロンプトのリセットに失敗しました: $error';
  }

  @override
  String get autoSummaryInvalidFormat => '無効な要約プロンプト形式です';

  @override
  String get autoSummaryEmptyItems => 'プロンプト項目が空です';

  @override
  String get autoSummaryImportSuccess => '要約プロンプトをインポートしました';

  @override
  String autoSummaryImportFailed(String error) {
    return 'インポートに失敗しました: $error';
  }

  @override
  String get autoSummaryTabBasic => '基本情報';

  @override
  String get autoSummaryTabParameters => 'パラメーター';

  @override
  String get autoSummaryTabPrompt => 'プロンプト';

  @override
  String get autoSummarySection => '自動要約設定';

  @override
  String get autoSummaryEnableTitle => '自動要約';

  @override
  String get autoSummaryEnableSubtitle => 'トークン上限を超えると自動で要約を生成します';

  @override
  String get autoSummaryAgentTitle => 'エージェントモード';

  @override
  String get autoSummaryAgentSubtitle => '構造化された世界観データを自動管理します';

  @override
  String get autoSummaryModelSection => '要約モデル';

  @override
  String get autoSummaryUseSubModel => 'サブモデルを使用';

  @override
  String get autoSummaryUseSubModelSubtitle => 'チャットモデル設定のサブモデルを使用します';

  @override
  String get autoSummaryStartCondition => '自動要約の開始条件';

  @override
  String get autoSummaryTokenHint => 'トークン数を入力';

  @override
  String get autoSummaryPeriod => '要約の間隔';

  @override
  String get autoSummaryMaxResponseSize => '最大応答サイズ';

  @override
  String get autoSummaryMaxResponseHelp => '生成できる最大トークン数です。';

  @override
  String get autoSummaryTemperature => '温度';

  @override
  String get autoSummaryTemperatureHelp => '高い値ほど創造的で多様な応答を生成します。';

  @override
  String get autoSummaryTopPHelp => '累積確率のしきい値です。低い値ほど集中した応答を生成します。';

  @override
  String get autoSummaryTopKHelp => '考慮する上位トークンの数です。';

  @override
  String get autoSummaryPresencePenalty => 'プレゼンスペナルティ';

  @override
  String get autoSummaryPresencePenaltyHelp =>
      '正の値は新しいトピックを促し、負の値は既存のトピックに集中します。';

  @override
  String get autoSummaryFrequencyPenalty => '頻度ペナルティ';

  @override
  String get autoSummaryFrequencyPenaltyHelp => '正の値は繰り返しを減らし、負の値は繰り返しを増やします。';

  @override
  String get autoSummaryPromptHelp =>
      '要約プロンプトの項目を設定します。「要約対象」の役割位置に要約するメッセージが自動で挿入されます。\n\n長押しで順番を変更できます。';

  @override
  String get autoSummaryNoItems => 'プロンプト項目がありません';

  @override
  String get autoSummaryAddItem => '項目を追加';

  @override
  String get autoSummaryResetDefault => 'デフォルトプロンプトにリセット';

  @override
  String get autoSummaryImport => 'インポート';

  @override
  String get autoSummaryExport => 'エクスポート';

  @override
  String get autoSummaryItemNameHint => '項目名 (例: システム設定)';

  @override
  String get autoSummaryItemRole => '役割';

  @override
  String get autoSummaryTargetMessageInfo => '要約するメッセージがここに自動挿入されます';

  @override
  String get autoSummaryItemPrompt => 'プロンプト';

  @override
  String get autoSummaryItemPromptHint => 'プロンプト内容を入力';

  @override
  String get autoSummaryNoModel => 'モデルなし';

  @override
  String get customModelTitle => 'カスタムモデル';

  @override
  String get customModelEmpty => 'カスタムプロバイダーがありません';

  @override
  String get customModelAddProvider => 'プロバイダーを追加';

  @override
  String get customModelEditProvider => 'プロバイダーを編集';

  @override
  String get customModelDeleteProviderTitle => 'プロバイダーを削除';

  @override
  String get customModelDeleteModelTitle => 'モデルを削除';

  @override
  String get customModelKeysExcluded => 'ファイルにAPIキーは含まれません。';

  @override
  String get customModelNoExportable => 'エクスポートできるカスタムモデルがありません';

  @override
  String get customModelSaveFailed => '保存に失敗しました';

  @override
  String customModelExportFailed(String error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String customModelImportSuccess(int providerCount, int modelCount) {
    return 'プロバイダー$providerCount件、モデル$modelCount件をインポートしました';
  }

  @override
  String customModelImportFailed(String error) {
    return 'インポートに失敗しました: $error';
  }

  @override
  String get customModelAddModel => 'モデルを追加';

  @override
  String get customModelEditModel => 'モデルを編集';

  @override
  String get customModelProviderUpdated => 'プロバイダーを更新しました';

  @override
  String get customModelProviderAdded => 'プロバイダーを追加しました';

  @override
  String get customModelProviderName => 'プロバイダー名';

  @override
  String get customModelProviderNameHint => '例: OpenRouter';

  @override
  String get customModelProviderNameRequired => 'プロバイダー名を入力してください';

  @override
  String get customModelEndpointHint => '例: https://openrouter.ai/api';

  @override
  String get customModelInvalidEndpoint =>
      'http:// または https:// で始まるサーバーの URL を入力してください。';

  @override
  String get customModelRetrySection => '失敗時の再試行';

  @override
  String get customModelRetryCount => '再試行回数';

  @override
  String get customModelEdit => '編集';

  @override
  String get customModelAdd => '追加';

  @override
  String get customModelUpdated => 'モデルを更新しました';

  @override
  String get customModelAdded => 'モデルを追加しました';

  @override
  String get customModelName => 'モデル名';

  @override
  String get customModelNameHint => '例: GPT-4o';

  @override
  String get customModelNameRequired => 'モデル名を入力してください';

  @override
  String get customModelId => 'モデルID';

  @override
  String get customModelIdHint => '例: openai/gpt-4o';

  @override
  String get customModelIdRequired => 'モデルIDを入力してください';

  @override
  String get customModelPriceSection => '価格 (任意)';

  @override
  String customModelDeleteProviderWithModels(String name, int count) {
    return 'プロバイダー \'$name\' とその配下の$count件のモデルを削除しますか？';
  }

  @override
  String customModelDeleteProvider(String name) {
    return 'プロバイダー \'$name\' を削除しますか？';
  }

  @override
  String customModelDeleteModel(String name) {
    return 'モデル \'$name\' を削除しますか？';
  }

  @override
  String get promptEditDefaultName => 'デフォルト';

  @override
  String get promptEditNewFolderName => '新しいフォルダ';

  @override
  String get promptEditDefaultRuleName => '正規表現ルール';

  @override
  String get promptEditDefaultPresetName => 'プリセット';

  @override
  String get promptEditDefaultConditionName => '条件';

  @override
  String get promptEditUpdated => 'プロンプトを更新しました';

  @override
  String get promptEditCreated => 'プロンプトを作成しました';

  @override
  String promptEditSaveFailed(String error) {
    return 'プロンプトの保存に失敗しました: $error';
  }

  @override
  String get promptEditTitleView => 'プロンプトを表示';

  @override
  String get promptEditTitleEdit => 'プロンプトを編集';

  @override
  String get promptEditTitleNew => '新しいプロンプト';

  @override
  String get promptEditTabBasic => '基本情報';

  @override
  String get promptEditTabParameters => 'パラメーター';

  @override
  String get promptEditTabPrompt => 'プロンプト';

  @override
  String get promptEditTabRegex => '正規表現';

  @override
  String get promptEditTabOther => 'その他';

  @override
  String get promptTemplateSystem => 'システム';

  @override
  String get promptTemplateCharacter => 'システムプロンプト';

  @override
  String get promptTemplateUser => 'ユーザー情報';

  @override
  String get promptTemplateSummary => '要約履歴';

  @override
  String get promptTemplateHistory => 'チャット履歴';

  @override
  String get promptTemplateInstruction => 'システム指示';

  @override
  String get promptEditNameLabel => 'プロンプト名';

  @override
  String get promptEditNameHint => '例: フレンドリーアシスタント、専門家モード';

  @override
  String get promptEditNameRequired => 'プロンプト名を入力してください';

  @override
  String get promptEditDescriptionTitle => '説明';

  @override
  String get promptEditDescriptionHint => 'このプロンプトの説明を入力してください';

  @override
  String get promptEditMaxInputSize => '最大入力サイズ';

  @override
  String get promptEditMaxInputHelp => '入力できる最大トークン数です。';

  @override
  String get promptEditThinkingTokens => '思考トークン';

  @override
  String get promptEditThinkingHelp => '思考に使うトークン数です。';

  @override
  String get promptEditStopStrings => '停止文字列';

  @override
  String get promptEditStopStringsHint => '文字列を入力して追加';

  @override
  String get promptEditThinkingConfig => '思考機能の設定';

  @override
  String get promptEditThinkingTokenCount => '思考トークン数';

  @override
  String get promptEditThinkingTokenHelp => '思考に使う最大トークン数です。';

  @override
  String get promptEditThinkingLevel => '思考レベル';

  @override
  String get chatModelTitle => 'チャットモデル';

  @override
  String get chatModelTabMain => 'メインモデル';

  @override
  String get chatModelTabSub => 'サブモデル';

  @override
  String get chatModelSubInfo =>
      'サブモデルはSNS要約などに使われます。\n設定するとそれらの機能のデフォルトモデルが変更されます。';

  @override
  String get chatModelProviderSection => 'プロバイダー';

  @override
  String get chatModelUsedModelSection => '使用中モデル';

  @override
  String get chatModelInfoSection => 'モデル情報';

  @override
  String get chatModelManagement => 'カスタムモデル管理';

  @override
  String get chatModelApiKeyDeleteContent => 'このAPIキーを削除しますか？';

  @override
  String get chatModelVertexValidationFailed => 'サービスアカウントの検証に失敗しました';

  @override
  String get chatModelNewApiKey => '新しいAPIキー';

  @override
  String get chatModelJsonAdd => 'JSONを追加';

  @override
  String get chatModelKeyAdd => 'キーを追加';

  @override
  String get chatModelNoApiKey => '登録されたAPIキーがありません';

  @override
  String get apiKeyDeleted => 'API キーを削除しました。';

  @override
  String apiKeyDeleteFailed(String error) {
    return 'API キーを削除できませんでした。$error';
  }

  @override
  String apiKeyActivated(int number) {
    return 'API キー $number を使用します。';
  }

  @override
  String apiKeyNumber(int number) {
    return 'キー $number';
  }

  @override
  String get apiKeyMultiInfo => 'プロバイダーごとに複数のAPIキーを登録できます。';

  @override
  String get apiKeyRetryDescription =>
      'リクエストがエラーで失敗した場合、このプロバイダーへのすべてのリクエスト(チャット・要約・SNSなど)を設定した回数まで自動で再送します。';

  @override
  String chatPromptListLoadFailed(String error) {
    return 'プロンプト一覧の読み込みに失敗しました: $error';
  }

  @override
  String chatPromptSelectFailed(String error) {
    return 'プロンプトの選択に失敗しました: $error';
  }

  @override
  String get chatPromptDeleted => 'プロンプトを削除しました';

  @override
  String chatPromptDeleteFailed(String error) {
    return 'プロンプトの削除に失敗しました: $error';
  }

  @override
  String get chatPromptDefaultSelect => 'デフォルトプロンプトを選択';

  @override
  String get chatPromptEmpty => '空のプロンプト';

  @override
  String get chatPromptCopied => 'プロンプトをコピーしました';

  @override
  String chatPromptCopyFailed(String error) {
    return 'プロンプトのコピーに失敗しました: $error';
  }

  @override
  String get chatPromptResetTitle => 'リセット';

  @override
  String get chatPromptResetContent => 'すべてのデフォルトプロンプトを初期状態に戻しますか？';

  @override
  String get chatPromptResetSuccess => 'デフォルトプロンプトをリセットしました';

  @override
  String chatPromptResetFailed(String error) {
    return 'デフォルトプロンプトのリセットに失敗しました: $error';
  }

  @override
  String chatPromptExportFailed(String error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get chatPromptImportSuccess => 'プロンプトをインポートしました';

  @override
  String chatPromptImportFailed(String error) {
    return 'インポートに失敗しました: $error';
  }

  @override
  String get chatPromptListEmpty => 'プロンプトがありません';

  @override
  String get communityAnonymous => '匿名';

  @override
  String get communityNeedDescription => '先にキャラクターの説明または要約を記入してください。';

  @override
  String communityGenerateFailed(String error) {
    return '生成に失敗しました: $error';
  }

  @override
  String communityRegisterFailed(String error) {
    return '投稿に失敗しました: $error';
  }

  @override
  String get communityWritePost => '投稿を書く';

  @override
  String get communityNickname => 'ニックネーム';

  @override
  String get communityTitle => 'タイトル';

  @override
  String get communityContent => '内容';

  @override
  String get communityRegister => '投稿';

  @override
  String get communityWriteComment => 'コメントを書く';

  @override
  String get communityCommentContent => 'コメント';

  @override
  String get communityCommentDeleteTitle => 'コメントを削除';

  @override
  String get communityCommentDeleteContent => 'このコメントを削除しますか？';

  @override
  String get communityPostDeleteTitle => '投稿を削除';

  @override
  String get communityPostDeleteContent => 'この投稿を削除しますか？';

  @override
  String get communityDefaultName => '自由掲示板';

  @override
  String get communitySettingsTooltip => '設定';

  @override
  String get communityRefreshTooltip => '新しい投稿を生成';

  @override
  String get communityNoPostsTitle => 'まだ投稿がありません';

  @override
  String get communityNoPostsSubtitle => '引っ張って更新してください';

  @override
  String get communityCommentLabel => 'コメントを追加';

  @override
  String get communityUsedModelSection => '使用中モデル';

  @override
  String get communityModelPreset => 'モデル設定';

  @override
  String get communityProvider => 'プロバイダー';

  @override
  String get communityChatModel => 'チャットモデル';

  @override
  String get communitySettingsSection => 'コミュニティ設定';

  @override
  String get communityNameLabel => 'コミュニティ名';

  @override
  String get communityToneLabel => 'コミュニティの雰囲気';

  @override
  String get communityLanguageLabel => '使用言語';

  @override
  String get characterViewTabInfo => '情報';

  @override
  String get characterViewTabChat => 'チャット';

  @override
  String get characterViewTagline => '一言紹介';

  @override
  String get characterViewKeywords => 'キーワード';

  @override
  String get characterViewPersona => 'ペルソナ';

  @override
  String get characterViewStartSetting => '開始設定';

  @override
  String get characterViewStartContext => '開始状況';

  @override
  String get characterViewStartMessage => '開始メッセージ';

  @override
  String get characterViewNewChat => '新しいチャット';

  @override
  String get characterViewChatCreateFailed => 'チャットの作成に失敗しました';

  @override
  String get characterViewNoChats => 'チャットがありません';

  @override
  String get characterViewStartNewChat => '新しいチャットを始めよう';

  @override
  String agentChatErrorPrefix(String error) {
    return 'エラー: $error';
  }

  @override
  String get agentChatResetTitle => '会話をリセット';

  @override
  String get agentChatResetContent => 'すべての会話履歴が削除されます。続けますか？';

  @override
  String get agentChatResetTooltip => '会話をリセット';

  @override
  String get agentChatIntro => 'キャラクターの作成・編集・修正をお手伝いします';

  @override
  String get agentChatUserLabel => '私';

  @override
  String get agentChatUsedModel => '使用中モデル';

  @override
  String get agentChatModelPreset => 'モデル設定';

  @override
  String get agentChatProvider => 'プロバイダー';

  @override
  String get agentChatModel => 'チャットモデル';

  @override
  String get agentChatWaiting => '応答を待っています...';

  @override
  String get agentChatHint => 'メッセージを入力';

  @override
  String diaryGenerateFailed(String error) {
    return '日記の生成に失敗しました: $error';
  }

  @override
  String get diaryIncompleteResponse => '日記の本文が空のため保存できませんでした。もう一度お試しください。';

  @override
  String get diaryChangedWhileGenerating => '生成中に日記が変更されたため、上書きしませんでした。';

  @override
  String get diaryGenerateTitle => '日記を生成';

  @override
  String diaryGenerateContent(String date) {
    return '$dateの日記を生成しますか？';
  }

  @override
  String get diaryDeleteTitle => '日記を削除';

  @override
  String get diaryDeleteContent => 'この日記を削除しますか？';

  @override
  String get diaryRegenerateTitle => '日記を再生成';

  @override
  String diaryRegenerateContent(String date) {
    return '$dateの日記を再生成しますか？ 新しい日記が完成したら既存の日記を置き換えます。';
  }

  @override
  String get diarySettingsTooltip => '設定';

  @override
  String get diaryDaySun => '日';

  @override
  String get diaryDayMon => '月';

  @override
  String get diaryDayTue => '火';

  @override
  String get diaryDayWed => '水';

  @override
  String get diaryDayThu => '木';

  @override
  String get diaryDayFri => '金';

  @override
  String get diaryDaySat => '土';

  @override
  String get diarySelectDate => '日付を選択してください';

  @override
  String get diaryGenerating => '日記を生成しています...';

  @override
  String get diaryNoEntries => 'まだ日記がありません';

  @override
  String get diaryRegenerateTooltip => '再生成';

  @override
  String get diaryUsedModel => '使用中モデル';

  @override
  String get diaryModelPreset => 'モデル設定';

  @override
  String get diaryProvider => 'プロバイダー';

  @override
  String get diaryChatModel => 'チャットモデル';

  @override
  String get diarySettingsSection => '日記設定';

  @override
  String get diaryAutoGenerate => '自動生成';

  @override
  String get diaryAutoGenerateDesc => 'チャット内の日付が変わると自動で日記を生成します。';

  @override
  String get characterBookInvalidFormat => '無効な設定集の形式です';

  @override
  String get characterBookNoImport => 'インポートする設定がありません';

  @override
  String characterBookImportFailed(String error) {
    return 'インポートに失敗しました: $error';
  }

  @override
  String get characterBookNoExport => 'エクスポートする設定がありません';

  @override
  String get characterBookSaveFailed => '保存に失敗しました';

  @override
  String characterBookExportFailed(String error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get characterBookNewFolder => '新しいフォルダ';

  @override
  String get characterBookNewItem => '新しい設定';

  @override
  String get characterBookFolderDeleteTitle => 'フォルダを削除';

  @override
  String get characterBookSection => '設定集';

  @override
  String get characterBookSectionHelp =>
      'このキャラクターの世界観に関する情報を設定集に追加できます。\n\n長押しで順番を変更できます。';

  @override
  String get characterBookAddItem => '設定を追加';

  @override
  String get characterBookAddFolder => 'フォルダを追加';

  @override
  String get characterBookEmpty => '設定集の項目がありません';

  @override
  String get characterBookNameHint => '設定名';

  @override
  String get characterBookActivationCondition => '発動条件';

  @override
  String get characterBookActivationKey => 'アクティベーションキー';

  @override
  String get characterBookKeysHint => 'カンマ区切りで入力 (例: 魔法, 戦闘)';

  @override
  String get characterBookSecondaryKey => 'セカンダリキー';

  @override
  String get characterBookInsertionOrder => '挿入順';

  @override
  String get characterBookContent => '内容';

  @override
  String get characterBookContentHint => '設定内容を入力してください';

  @override
  String get characterBookCategoryCharacter => '登場人物';

  @override
  String get characterBookCategoryLocation => '地域/場所';

  @override
  String get characterBookCategoryEvent => '歴史/事件';

  @override
  String get characterBookCategoryOther => 'その他';

  @override
  String get characterBookAutoSummaryInsert => '自動要約挿入';

  @override
  String get characterBookAutoSummaryInsertHelp =>
      '自動要約挿入を有効にすると、最初のメッセージ進行時にエージェントへ自動でコピーされます。';

  @override
  String get characterBookAutoSummaryInsertOn => '挿入';

  @override
  String get characterBookAutoSummaryInsertOff => '未挿入';

  @override
  String get characterBookOneLineDescription => '一行説明';

  @override
  String get characterBookOneLineDescriptionHelp =>
      '一行説明は常時モデルに送信されます。形式: 名前|一行説明 (例: 洪吉童|25歳、男性、黒髪黒目、義賊)';

  @override
  String get characterBookOneLineHintCharacter => '25歳、男性、黒髪黒目、義賊';

  @override
  String get characterBookOneLineHintLocation => '韓国の古名';

  @override
  String get characterBookOneLineHintEvent => '朝鮮建国';

  @override
  String get characterBookOneLineHintOther => '一行説明';

  @override
  String get characterBookFieldAppearance => '外見';

  @override
  String get characterBookFieldGender => '性別';

  @override
  String get characterBookFieldGenderOther => '性別（その他）';

  @override
  String get characterBookFieldGenderMale => '男性';

  @override
  String get characterBookFieldGenderFemale => '女性';

  @override
  String get characterBookFieldAge => '年齢';

  @override
  String get characterBookFieldPersonality => '性格';

  @override
  String get characterBookFieldPast => '過去';

  @override
  String get characterBookFieldAbilities => '能力';

  @override
  String get characterBookFieldDialogueStyle => '台詞スタイル';

  @override
  String get characterBookFieldSetting => '設定';

  @override
  String get characterBookFieldDatetime => '日時';

  @override
  String get characterBookFieldEventContent => '内容';

  @override
  String get characterBookFieldResult => '結果';

  @override
  String get characterBookFieldImages => '画像';

  @override
  String get characterBookImagesEmpty => '登録された画像がありません';

  @override
  String get characterBookImagesEmptyReadOnly => '画像なし';

  @override
  String get characterBookImagesAddButton => '画像を追加';

  @override
  String get characterBookFieldSubNames => 'サブ名';

  @override
  String get characterBookFieldSubNamesHint => 'カンマ区切り（例: Alice, alice）';

  @override
  String get newsArticleDeleteTitle => '記事を削除';

  @override
  String get newsArticleDeleteContent => 'この記事を削除しますか？';

  @override
  String get newsEmptyTitle => 'まだ記事がありません';

  @override
  String get newsEmptySubtitle => '引っ張ってニュースを読み込んでください';

  @override
  String get newsRefreshTooltip => '新しい記事を生成';

  @override
  String get promptItemsTitle => 'プロンプト項目';

  @override
  String get promptItemsTitleHelp =>
      'AIに送るプロンプト項目を追加してください。順番通りに送信されます。\n\n長押しで順番を変更できます。';

  @override
  String get promptItemsAddItem => '項目を追加';

  @override
  String get promptItemsAddFolder => 'フォルダを追加';

  @override
  String get promptItemsEmpty => 'プロンプト項目がありません';

  @override
  String get promptItemsNameHint => '項目名 (例: システム設定, キャラクターの性格)';

  @override
  String get promptItemsLabelEnable => '有効';

  @override
  String get promptItemsLabelRole => '役割';

  @override
  String get promptItemsLabelPrompt => 'プロンプト';

  @override
  String get promptItemsPromptHint => 'AIの役割と応答スタイルを定義してください';

  @override
  String get promptItemsConditionSelect => '条件を選択';

  @override
  String get promptItemsConditionSelectHint => '条件を選択してください';

  @override
  String get promptItemsConditionNoName => '名前なし';

  @override
  String get promptItemsConditionValue => '条件の値';

  @override
  String get promptItemsConditionEnabled => '有効';

  @override
  String get promptItemsConditionDisabled => '無効';

  @override
  String get promptItemsSingleSelectItems => '選択項目';

  @override
  String get promptItemsSingleSelectHint => '項目を選択してください';

  @override
  String get promptItemsChatSettings => '設定';

  @override
  String get promptItemsRecentChatCount => '直近チャットの件数';

  @override
  String get promptItemsRecentChatCountHint => '件数';

  @override
  String get promptItemsChatStartPos => '以前のチャット開始位置';

  @override
  String get promptItemsChatStartPosHint => '開始位置';

  @override
  String get promptItemsChatEndPos => '以前のチャット終了位置';

  @override
  String get promptItemsChatEndPosHint => '終了位置';

  @override
  String get promptConditionsTitle => 'プロンプト条件';

  @override
  String get promptConditionsTitleHelp =>
      'プロンプトに適用する条件を設定します。\n\n• トグル: ON/OFFスイッチ\n• 一択選択: 複数の項目から一つを選択\n• 変数置換: 変数名を選択した項目に置き換える';

  @override
  String get promptConditionsAddButton => '条件を追加';

  @override
  String get promptConditionsNewName => '新しい条件';

  @override
  String get promptConditionsNameHint => '条件名 (例: 話し方, 雰囲気)';

  @override
  String get promptConditionsLabelType => 'タイプ';

  @override
  String get promptConditionsLabelVarName => '変数名';

  @override
  String get promptConditionsVarNameHint => '変数名';

  @override
  String get promptConditionsLabelOptions => '選択肢';

  @override
  String get promptConditionsOptionsEmpty => '選択肢がありません';

  @override
  String get promptConditionsOptionAddHint => '選択肢名を入力';

  @override
  String get promptPresetsTitle => 'プロンプト条件プリセット';

  @override
  String get promptPresetsTitleHelp =>
      'プロンプト条件の値をあらかじめ設定したプリセットです。\n\nチャット中にプリセットを選ぶと条件値が一括適用されます。';

  @override
  String get promptPresetsAddButton => 'プリセットを追加';

  @override
  String get promptPresetsNewName => '新しいプリセット';

  @override
  String get promptPresetsLabelName => '名前';

  @override
  String get promptPresetsNameHint => 'プリセット名';

  @override
  String get promptPresetsLabelConditions => '条件一覧';

  @override
  String get promptPresetsConditionNoName => '名前なし';

  @override
  String get promptPresetsSelectHint => '項目を選択してください';

  @override
  String get promptPresetsCustomLabel => 'その他';

  @override
  String get promptPresetsCustomInputLabel => '直接入力';

  @override
  String get promptPresetsCustomInputHint => '値を入力してください';

  @override
  String get promptRegexTitle => '正規表現ルール';

  @override
  String get promptRegexTitleHelp =>
      '正規表現(RegExp)を使ってテキストを変換します。\n\nプロパティによって適用タイミングが異なります:\n• 入力文の修正: ユーザー入力テキストに適用\n• 出力文の修正: AI応答テキストに適用\n• 送信データの修正: API送信データに適用\n• 表示画面の修正: 画面表示時のみ適用';

  @override
  String get promptRegexEmpty => '正規表現ルールがありません';

  @override
  String promptRegexRuleDefaultName(int index) {
    return 'ルール $index';
  }

  @override
  String get promptRegexNameHint => 'ルール名 (例: OOC除去, タグ変換)';

  @override
  String get promptRegexLabelTarget => '対象';

  @override
  String get promptRegexLabelPattern => '正規表現パターン';

  @override
  String get promptRegexPatternHint => '例: \\(OOC:.*?\\)';

  @override
  String get promptRegexLabelReplacement => '変換形式';

  @override
  String get promptRegexReplacementHint =>
      'マッチしたテキストがこの形式に変換されます\n\nキャプチャグループ: \$1, \$2, ...';

  @override
  String get promptRegexAddButton => 'ルールを追加';

  @override
  String get backupTitle => 'バックアップと復元';

  @override
  String get backupSectionTitle => 'バックアップを作成';

  @override
  String get backupWebSectionDesc =>
      'キャラクター、画像、チャット、プロンプト、カスタムモデル、設定をJSONファイルに保存します。ウェブ版のバックアップにAPIキーは含まれません。';

  @override
  String get backupWebRestoreDesc =>
      'Flanのウェブ版で作成した.jsonファイルを選択してください。復元後、必要なAPIキーを再入力してください。';

  @override
  String get backupWebInvalidFile => 'Flanのウェブ版で作成した.jsonファイルを選択してください。';

  @override
  String get backupSectionDesc =>
      'キャラクター、画像、チャット、プロンプト、カスタムモデル、設定をZIPファイルに保存します。保存済みのAPIキーが含まれる場合があるため、安全に保管してください。';

  @override
  String get backupCreateButton => 'バックアップファイルを作成';

  @override
  String get backupRestoreTitle => 'バックアップを復元';

  @override
  String get backupRestoreDesc => 'バックアップの.zipファイルを選んでデータを復元します。(旧.dbファイルも対応)';

  @override
  String get backupRestoreWarning => '注意: 現在のデータはバックアップの内容に置き換えられます。';

  @override
  String get backupRestoreButton => 'バックアップファイルを選択';

  @override
  String get backupProcessing => '処理中...';

  @override
  String get backupProgressDb => 'データベース準備中...';

  @override
  String backupProgressFiles(int current, int total) {
    return 'ファイル圧縮中... ($current/$total)';
  }

  @override
  String get backupProgressSaving => 'バックアップファイル保存中...';

  @override
  String get backupRestoreProgressReading => 'バックアップファイル読み込み中...';

  @override
  String backupRestoreProgressFiles(int current, int total) {
    return 'ファイル復元中... ($current/$total)';
  }

  @override
  String get backupRestoreProgressDb => 'データベース復元中...';

  @override
  String backupSuccessDownloads(String fileName) {
    return 'バックアップ完了: Downloads/$fileName';
  }

  @override
  String backupSuccessIos(String fileName) {
    return 'バックアップ完了: $fileName';
  }

  @override
  String get backupSaveFailed => 'ファイルの保存に失敗しました';

  @override
  String backupFailed(String error) {
    return 'バックアップに失敗しました: $error';
  }

  @override
  String get backupInvalidFile => '.zipまたは.dbのバックアップファイルを選択してください';

  @override
  String get backupZipNoDb => 'ZIPファイルにbackup.dbが見つかりません';

  @override
  String get backupRestoreConfirmTitle => 'バックアップを復元';

  @override
  String backupRestoreConfirmContent(String createdAt) {
    return 'バックアップ日時: $createdAt\n\n既存のデータがすべて削除され、バックアップデータに置き換えられます。\n続けますか？';
  }

  @override
  String get backupRestoreConfirmButton => '復元';

  @override
  String get backupRestoreSuccessTitle => '復元完了';

  @override
  String get backupRestoreSuccessContent =>
      '復元が完了しました。確認すると、復元したデータでホーム画面を開きます。';

  @override
  String backupRestoreFailed(String error) {
    return '復元に失敗しました: $error';
  }

  @override
  String get backupCreatedAtUnknown => '不明';

  @override
  String get logTitle => 'APIログ';

  @override
  String get logDeleteAllTooltip => 'すべて削除';

  @override
  String get logInfoMessage =>
      'APIリクエストとレスポンスのログを確認できます。\n7日以上経過したログは自動削除されます。';

  @override
  String get logEmpty => 'ログがありません';

  @override
  String get logAutoSummaryLabel => '自動要約';

  @override
  String get logDeleteTitle => 'ログを削除';

  @override
  String get logDeleteContent => 'このログを削除しますか？';

  @override
  String get logDeleteSuccess => 'ログを削除しました';

  @override
  String logDeleteFailed(String error) {
    return 'ログの削除に失敗しました: $error';
  }

  @override
  String get logDeleteAllTitle => 'すべてのログを削除';

  @override
  String get logDeleteAllContent => 'すべてのログを削除しますか？この操作は元に戻せません。';

  @override
  String get logDeleteAllSuccess => 'すべてのログを削除しました';

  @override
  String logLoadFailed(String error) {
    return 'ログの読み込みに失敗しました: $error';
  }

  @override
  String get logDetailTitle => 'ログ詳細';

  @override
  String get logDetailInfoSection => '基本情報';

  @override
  String get logDetailTime => '時間';

  @override
  String get logDetailType => 'タイプ';

  @override
  String get logDetailModel => 'モデル';

  @override
  String get logDetailChatRoomId => 'チャットルームID';

  @override
  String get logDetailCharacterId => 'キャラクターID';

  @override
  String get logDetailCopied => 'クリップボードにコピーしました';

  @override
  String get logDetailFormatLabel => 'フォーマット';

  @override
  String get statisticsTitle => '統計';

  @override
  String get statisticsNoData => 'データがありません';

  @override
  String get statisticsPeriod7Days => '7日';

  @override
  String get statisticsPeriod30Days => '30日';

  @override
  String get statisticsPeriodAll => '全期間';

  @override
  String get statisticsCost => '推定コスト';

  @override
  String get statisticsTokens => '合計トークン';

  @override
  String get statisticsMessages => 'メッセージ';

  @override
  String statisticsDailyTokens(String tokens) {
    return '$tokensトークン';
  }

  @override
  String statisticsDailyMessages(int count) {
    return '$count件のメッセージ';
  }

  @override
  String statisticsModelMessages(int count) {
    return '$count件';
  }

  @override
  String statisticsDailyModels(int count) {
    return '$count件のモデル';
  }

  @override
  String statisticsDateFormat(String year, String month, String day) {
    return '$year年$month月$day日';
  }

  @override
  String get statisticsTokenInput => '入力';

  @override
  String get statisticsTokenOutput => '出力';

  @override
  String get statisticsTokenCached => 'キャッシュ';

  @override
  String get statisticsTokenThinking => '思考';

  @override
  String get tokenizerTitle => 'トークナイザー';

  @override
  String get tokenizerSectionTitle => 'トークナイザーを選択';

  @override
  String get tokenizerLabel => 'トークナイザー';

  @override
  String get tokenizerDescription =>
      'トークナイザーはテキストをトークンに変換する方式を決定します。モデルによって適切なトークナイザーが異なる場合があります。';

  @override
  String get profileTabLabelName => '名前';

  @override
  String get profileTabNameHelp => 'キャラクターの固有名を入力してください。';

  @override
  String get profileTabNameHint => 'キャラクターの名前を入力してください。';

  @override
  String get profileTabNameValidation => 'キャラクター名を入力してください';

  @override
  String get profileTabLabelNickname => 'ニックネーム';

  @override
  String get profileTabNicknameHelp =>
      'プロンプトのchar変数の代わりに使う呼称です。空白の場合は名前が使われます。';

  @override
  String get profileTabNicknameHint => 'キャラクターのニックネームを入力してください。';

  @override
  String get profileTabLabelCreatorNotes => '一言紹介';

  @override
  String get profileTabCreatorNotesHelp => 'キャラクターを一言で表す文を書いてください。';

  @override
  String get profileTabCreatorNotesHint => 'キャラクターの簡単な紹介を入力してください。';

  @override
  String get profileTabLabelKeywords => 'キーワード';

  @override
  String get profileTabKeywordsHelp => 'キャラクターを表すキーワードをカンマ(,)区切りで入力してください。';

  @override
  String get profileTabKeywordsHint => '例: ファンタジー, 男性';

  @override
  String get startScenarioTitle => '開始設定';

  @override
  String get startScenarioTitleHelp => '会話の開始設定情報を追加できます。';

  @override
  String get startScenarioEmpty => '開始設定がありません';

  @override
  String get startScenarioAddButton => '開始設定を追加';

  @override
  String get startScenarioNewName => '新しい開始設定';

  @override
  String get startScenarioNameHint => '開始設定名';

  @override
  String get startScenarioStartSettingLabel => '開始設定';

  @override
  String get startScenarioStartSettingInfo => 'この内容は要約の前に挿入され、削除されません。';

  @override
  String get startScenarioStartSettingHint => '開始設定の内容を入力してください';

  @override
  String get startScenarioStartMessageLabel => '開始メッセージ';

  @override
  String get startScenarioStartMessageHint => '開始メッセージを入力してください';

  @override
  String get personaTitle => 'ペルソナ';

  @override
  String get personaTitleHelp => 'キャラクターのペルソナ情報を追加できます。';

  @override
  String get personaEmpty => 'ペルソナがありません';

  @override
  String get personaAddButton => 'ペルソナを追加';

  @override
  String get personaNewName => '新しいペルソナ';

  @override
  String get personaNameHint => 'ペルソナ名';

  @override
  String get personaContentLabel => '内容';

  @override
  String get personaContentHint => 'ペルソナの内容を入力してください';

  @override
  String get coverImageTitle => 'カバー';

  @override
  String get coverImageTitleHelp => 'キャラクターのカバー画像を追加できます。';

  @override
  String get coverImageEmpty => 'カバー画像がありません';

  @override
  String get coverImageAddButton => 'カバー画像を追加';

  @override
  String coverImageDefaultName(int index) {
    return 'カバー $index';
  }

  @override
  String coverImageSaveError(String error) {
    return '画像の保存に失敗しました: $error';
  }

  @override
  String get additionalImageTitle => '追加画像';

  @override
  String get additionalImageTitleHelp => 'キャラクターに関連する参考画像を追加できます。';

  @override
  String get additionalImageEmpty => '追加画像がありません';

  @override
  String get additionalImageAddButton => '画像を追加';

  @override
  String additionalImageDefaultName(int index) {
    return '画像 $index';
  }

  @override
  String additionalImageSaveError(String error) {
    return '画像の保存に失敗しました: $error';
  }

  @override
  String get backgroundImageTitle => '背景画像';

  @override
  String get backgroundImageTitleHelp => 'チャットルームに透かしとして表示する背景画像を追加できます。';

  @override
  String get backgroundImageEmpty => '背景画像がありません';

  @override
  String get backgroundImageAddButton => '画像を追加';

  @override
  String backgroundImageDefaultName(int index) {
    return '背景 $index';
  }

  @override
  String backgroundImageSaveError(String error) {
    return '画像の保存に失敗しました: $error';
  }

  @override
  String get detailSettingsTitle => '世界観設定';

  @override
  String get detailSettingsTitleHelp => 'このキャラクターが属する世界観や背景を自由に記述してください。';

  @override
  String get detailSettingsHint => '世界観設定を入力してください。';

  @override
  String get chatBottomPanelTitle => 'ビューアー';

  @override
  String get chatBottomPanelFontSize => '文字サイズ';

  @override
  String get chatBottomPanelLineHeight => '行間';

  @override
  String get chatBottomPanelParagraphSpacing => '段落間隔';

  @override
  String get chatBottomPanelParagraphWidth => '段落幅';

  @override
  String get chatBottomPanelParagraphAlign => '段落揃え';

  @override
  String get chatBottomPanelAlignLeft => '左揃え';

  @override
  String get chatBottomPanelAlignJustify => '両端揃え';

  @override
  String get chatBottomPanelViewMode => 'ビューモード';

  @override
  String get chatBottomPanelViewModeNovel => '小説型';

  @override
  String get chatBottomPanelViewModeConversation => '会話型';

  @override
  String get chatBottomPanelViewModeCombination => '組み合わせ型';

  @override
  String get tutorialStepGoogleAiAccess => 'Google AI Studioにアクセス';

  @override
  String get tutorialStepGoogleAiPayment => '支払いアカウントを作成 (有料モデル使用時に必要)';

  @override
  String get tutorialStepGetApiKey => 'Get API Keyをクリック';

  @override
  String get tutorialStepCreateApiKey => 'Create API Keyを選択';

  @override
  String get tutorialStepCopyKey => '生成されたキーをコピーして上に貼り付け';

  @override
  String get tutorialStepVertexAccess => 'Google Cloud Consoleにアクセス';

  @override
  String get tutorialStepVertexBilling => '支払いアカウントを作成してプロジェクトに連携';

  @override
  String get tutorialStepVertexServiceAccount => 'IAM → サービスアカウント → アカウント作成';

  @override
  String get tutorialStepVertexRole => 'Vertex AI Userロールを付与';

  @override
  String get tutorialStepVertexCreateKey => 'キーを作成 → JSON → ダウンロード';

  @override
  String get tutorialStepOpenaiAccess => 'OpenAI Platformにアクセス';

  @override
  String get tutorialStepApiKeysMenu => 'API Keysメニューを選択';

  @override
  String get tutorialStepCreateSecretKey => 'Create new secret keyをクリック';

  @override
  String get tutorialStepAnthropicAccess => 'Anthropic Consoleにアクセス';

  @override
  String get tutorialStepAnthropicCreate => 'Create Keyをクリック';

  @override
  String tutorialModelPrice(String inputPrice, String outputPrice) {
    return '入力 $inputPrice/1M · 出力 $outputPrice/1M';
  }

  @override
  String get legalDocumentKorean => '韓国語';

  @override
  String get newsTopicPolitics => '政治';

  @override
  String get newsTopicSociety => '社会';

  @override
  String get newsTopicEntertainment => 'エンタメ';

  @override
  String get newsTopicEconomy => '経済';

  @override
  String get newsTopicCulture => '文化';

  @override
  String get toolListCharacters => 'キャラクター一覧';

  @override
  String get toolGetCharacter => 'キャラクター取得';

  @override
  String get toolCreateCharacter => 'キャラクター作成';

  @override
  String get toolUpdateCharacter => 'キャラクター更新';

  @override
  String get toolCreatePersona => 'ペルソナ作成';

  @override
  String get toolUpdatePersona => 'ペルソナ更新';

  @override
  String get toolDeletePersona => 'ペルソナ削除';

  @override
  String get toolCreateStartScenario => '開始シナリオ作成';

  @override
  String get toolUpdateStartScenario => '開始シナリオ更新';

  @override
  String get toolDeleteStartScenario => '開始シナリオ削除';

  @override
  String get toolCreateCharacterBook => '設定集エントリ作成';

  @override
  String get toolUpdateCharacterBook => '設定集エントリ更新';

  @override
  String get toolDeleteCharacterBook => '設定集エントリ削除';

  @override
  String apiKeyLoadFailed(String error) {
    return 'APIキーの読み込みに失敗しました: $error';
  }

  @override
  String get apiKeyServiceAccountLabel => '(サービスアカウントJSON)';

  @override
  String get apiKeyValidationFailed => 'APIキーの検証に失敗しました';

  @override
  String apiKeySaved(String apiKeyType) {
    return '$apiKeyType APIキーを保存しました';
  }

  @override
  String get chatPromptEmptyHint => '+ ボタンを押して新しいプロンプトを追加しよう';

  @override
  String chatPromptItemCount(int count) {
    return '$count件の項目';
  }

  @override
  String customModelSubtitle(String format, int count) {
    return '$format · $count件のモデル';
  }

  @override
  String get agentChatDescription =>
      'Flan Agentはキャラクターの作成・編集ができます。作りたいキャラクターや修正したい内容をリクエストしてみてください。';

  @override
  String diaryTitle(String author) {
    return '$authorの日記';
  }

  @override
  String get characterCardOutfitLabel => '衣装 ';

  @override
  String get characterCardMemoLabel => 'メモ ';

  @override
  String get modelPresetPrimary => 'メインモデル';

  @override
  String get modelPresetSecondary => 'サブモデル';

  @override
  String get modelPresetCustom => 'カスタム';

  @override
  String get agentEntryTypeEpisode => '要約';

  @override
  String get agentEntryTypeCharacter => '登場人物';

  @override
  String get agentEntryTypeLocation => '地域/場所';

  @override
  String get agentEntryTypeItem => 'アイテム';

  @override
  String get agentEntryTypeEvent => '実績/出来事';

  @override
  String get settingsAiResponseLanguageOthers => 'その他 (カスタム)';

  @override
  String get settingsAiResponseLanguageOthersTitle => 'AI応答言語の入力';

  @override
  String get settingsAiResponseLanguageOthersHint => '言語名を入力 (例: French)';

  @override
  String get settingsAiResponseLanguageOthersLabel => '言語名';

  @override
  String get promptItemsLangNativeKorean => '韓国語';

  @override
  String get promptItemsLangNativeJapanese => '日本語';

  @override
  String get promptItemsLangNativeOther => '他の言語';

  @override
  String get promptItemsLangEnglish => '英語';

  @override
  String get promptItemsUseNativePrompt => '母国語プロンプトを使用';

  @override
  String get promptItemsUseEnglishPrompt => '英語プロンプトを使用';

  @override
  String get promptItemsTranslateToEnglish => '英語に自動翻訳';

  @override
  String get promptItemsTranslating => '翻訳中...';

  @override
  String get promptItemsTranslateSuccess => '英語プロンプトが更新されました';

  @override
  String get promptItemsTranslateSkipped => '変更された項目がありません';

  @override
  String promptItemsTranslateFailed(String error) {
    return '翻訳に失敗しました: $error';
  }

  @override
  String get promptItemsTranslateEmpty => '翻訳するプロンプト内容がありません';

  @override
  String get promptEditTemplateBehavior => 'テンプレート動作（RisuAI互換）';

  @override
  String get promptEditUserMessageInChatHistory => '新しいメッセージをチャット履歴の直後に入れる';

  @override
  String get promptEditUserMessageInChatHistoryHelp =>
      'オンにするとRisuAIと同様に新しいメッセージがチャット履歴項目の直後に入り、後の項目はその後に送信されます。オフにすると新しいメッセージは最後に送信されます。';

  @override
  String get promptEditSendChatAsSystem => 'チャットをシステムメッセージとして送信';

  @override
  String get promptEditSendChatAsSystemHelp =>
      'チャット履歴を「system: user: …」形式の指示として送信します（RisuAI sendChatAsSystem）。';

  @override
  String get promptEditSendName => 'チャットに名前を付けて送信';

  @override
  String get promptEditSendNameHelp =>
      'チャット履歴を名前タグ（<名前\'s Message>）で囲み、ユーザーメッセージとして送信します（RisuAI sendName）。';

  @override
  String get promptEditDefaultVariables => 'デフォルト変数';

  @override
  String get promptEditDefaultVariablesHelp =>
      '1行に1つ、キー=値の形式で入力します。まだ値のないチャット変数（getvar）はこの値を読みます。';

  @override
  String get promptEditDefaultVariablesHint => 'hp=100';

  @override
  String get characterEditTabEmotionImage => '感情画像';

  @override
  String get emotionImageTitle => '感情画像';

  @override
  String get emotionImageTitleHelp =>
      '画像名が感情名になります（例: happy, sad）。AIの返答ごとに合う感情画像を表示します。RisuAIの感情画像と互換性があります。';

  @override
  String get emotionImageEmpty => '感情画像がありません';

  @override
  String get emotionImageAddButton => '感情画像を追加';

  @override
  String get emotionModeNone => '使用しない';

  @override
  String get emotionModeClassifier => 'サブモデルが選択';

  @override
  String get emotionModeInline => '返答内のタグで選択';

  @override
  String get emotionModeNoneHelp => '感情画像を表示しません。';

  @override
  String get emotionModeClassifierHelp =>
      '返答の後にサブモデルが感情を1つ選び、メッセージの上に表示します。返答ごとにサブモデルの呼び出しが1回増えます。';

  @override
  String get emotionModeInlineHelp =>
      'AIが返答に<Emotion=\"名前\">タグを書き、その位置に画像を表示します。追加の呼び出しはありませんが、AIがタグを省くことがあります。';

  @override
  String get emotionInstructionsHelp =>
      '感情を選ばせる指示文です。空欄の場合はRisuAIのデフォルトを使用します。';

  @override
  String get communityNicknameAiHint => 'ニックネーム（空欄ならAIが決めます）';

  @override
  String get chatRoomSummarizeUpToTitle => 'ここまで要約';

  @override
  String get chatRoomSummarizeUpToContent =>
      '最初または直前のピンからこのメッセージまでを要約します。このメッセージがピン留めされていなければ、あわせてピン留めします。';

  @override
  String get chatRoomSummarizeUpToConfirm => '要約';

  @override
  String get chatRoomSummaryCreated => '要約を作成しました';

  @override
  String get communityEditPost => '投稿を編集';

  @override
  String get communityEditComment => 'コメントを編集';

  @override
  String get diaryEdit => '日記を編集';

  @override
  String get newsEditArticle => '記事を編集';

  @override
  String get chatDraftLabel => '下書き';

  @override
  String get chatDraftSaveFailed => '下書きを保存できませんでした。移動する前に入力内容をご確認ください。';

  @override
  String get globalSearch => '横断検索';

  @override
  String get searchPrompt => 'ルーム名、会話、投稿、コメント、ニュース、日記、設定集を検索できます。';

  @override
  String get searchFieldHint => '検索ワードを入力';

  @override
  String get searchClear => '検索ワードを消去';

  @override
  String get searchNoMatch => '検索結果がありません。';

  @override
  String get searchMissing => '元の項目が見つかりません。';

  @override
  String get searchFailed => '検索できませんでした。もう一度お試しください。';

  @override
  String get searchMore => '検索結果をさらに表示';

  @override
  String get searchPost => 'SNSの投稿';

  @override
  String get searchComment => 'SNSのコメント';

  @override
  String get searchRoom => 'チャットルーム';

  @override
  String get searchKnowledge => 'ルーム設定集';

  @override
  String get trashTitle => 'ゴミ箱';

  @override
  String get trashHelp => '削除した項目を30日間保管します。';

  @override
  String get trashMove => 'ゴミ箱に移動';

  @override
  String get trashMoveHelp => '関連する記録も移動します。設定のゴミ箱から30日以内に復元できます。';

  @override
  String get trashMoved => 'ゴミ箱に移動しました。';

  @override
  String get trashEmpty => 'ゴミ箱は空です。';

  @override
  String get trashEmptyAction => 'ゴミ箱を空にする';

  @override
  String get trashEmptyConfirm => 'ゴミ箱のすべての項目を完全に削除しますか？この操作は取り消せません。';

  @override
  String get trashRemove => '完全に削除';

  @override
  String get trashRemoveConfirm => 'この項目とゴミ箱内の関連項目を完全に削除しますか？この操作は取り消せません。';

  @override
  String get trashRestore => '復元';

  @override
  String get trashRestored => '元の場所に復元しました。';

  @override
  String get trashParent => '先に親項目を復元してください。';

  @override
  String get trashError => 'ゴミ箱の操作に失敗しました。もう一度お試しください。';

  @override
  String get trashExpires => '完全削除予定';

  @override
  String get trashNameFallback => '無題';

  @override
  String compatSkippedEntries(String indices) {
    return '内容に問題がある項目をスキップしました。項目番号 $indices';
  }

  @override
  String compatLoreImported(int count) {
    return '設定を$count件読み込みました。';
  }

  @override
  String get compatUnsupportedPreset =>
      '利用できるプロンプトがありません。チャット補完プリセットを選択してください。';

  @override
  String get compatOriginalFormat => '元の形式でエクスポート';

  @override
  String get compatRegexTitle => 'キャラクターの正規表現を適用';

  @override
  String get compatRegexNote =>
      'このカードの正規表現は表示内容や AI への送信内容を変更できます。信頼できる作成者のルールのみ適用してください。';

  @override
  String get compatAddModule => '外部モジュールのインポート';

  @override
  String get compatImportPersonas => 'ペルソナのインポート';

  @override
  String compatChatImport(int count, int variants) {
    return 'メッセージ$count件と別の返信$variants件を読み込みます。話者と選択した返信を保持します。';
  }

  @override
  String get compatSkippedRules => '未対応のルールは実行せずに保持しました。';

  @override
  String get compatTriggerNotice => '続きの生成など未対応の条件は通常の送信時に除外されます。';

  @override
  String get compatPresetNote =>
      '元のテンプレートと対応設定を書き出します。Flan 特有の条件やフォルダ、接続情報は除外されます。';

  @override
  String get compatModules => '外部モジュール';

  @override
  String compatPersonaCount(int count) {
    return 'ペルソナを$count件追加しました。';
  }

  @override
  String get compatModuleNote =>
      'このチャットで選択したモジュールを上から適用します。画像と未対応のスクリプトは除外されます。';

  @override
  String get compatModuleRemove => 'すべてのチャットからこのモジュールを削除しますか？';

  @override
  String get compatMacroWarning => '以下のマクロはそのまま送信される場合があります。';
}
