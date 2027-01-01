/// 多语言（安卓 v0.2.3 14 语言同步）。
/// 安卓译文原件拿不到【未核实语言清单与译文】，此处语言清单
/// 按常见 14 种自译核心界面文案；未覆盖的长文案回退简体中文，
/// 不假装全量翻译。拿到安卓译文后逐键替换。
class AppLanguage {
  const AppLanguage(this.code, this.nativeName);
  final String code;
  final String nativeName;
}

const appLanguages = <AppLanguage>[
  AppLanguage('zh-CN', '简体中文'),
  AppLanguage('zh-TW', '繁體中文'),
  AppLanguage('en', 'English'),
  AppLanguage('ja', '日本語'),
  AppLanguage('ko', '한국어'),
  AppLanguage('ru', 'Русский'),
  AppLanguage('es', 'Español'),
  AppLanguage('fr', 'Français'),
  AppLanguage('de', 'Deutsch'),
  AppLanguage('pt', 'Português'),
  AppLanguage('it', 'Italiano'),
  AppLanguage('ar', 'العربية'),
  AppLanguage('fa', 'فارسی'),
  AppLanguage('tr', 'Türkçe'),
];

bool isSupportedLanguage(String code) =>
    appLanguages.any((l) => l.code == code);

/// 键 → 14 语言译文（顺序同 appLanguages）。
const _table = <String, List<String>>{
  'home': ['首页','首頁','Home','ホーム','홈','Главная','Inicio','Accueil','Start','Início','Home','الرئيسية','خانه','Ana Sayfa'],
  'servers': ['服务器','伺服器','Servers','サーバー','서버','Серверы','Servidores','Serveurs','Server','Servidores','Server','الخوادم','سرورها','Sunucular'],
  'subscriptions': ['订阅','訂閱','Subscriptions','サブスクリプション','구독','Подписки','Suscripciones','Abonnements','Abonnements','Assinaturas','Abbonamenti','الاشتراكات','اشتراک‌ها','Abonelikler'],
  'settings': ['设置','設定','Settings','設定','설정','Настройки','Ajustes','Paramètres','Einstellungen','Configurações','Impostazioni','الإعدادات','تنظیمات','Ayarlar'],
  'routing': ['路由规则','路由規則','Routing','ルーティング','라우팅','Маршрутизация','Enrutamiento','Routage','Routing','Roteamento','Instradamento','التوجيه','مسیریابی','Yönlendirme'],
  'connection': ['连接与分应用','連接與分應用','Connection','接続','연결','Подключение','Conexión','Connexion','Verbindung','Conexão','Connessione','الاتصال','اتصال','Bağlantı'],
  'dns': ['DNS 防泄露','DNS 防洩漏','DNS anti-leak','DNS漏洩防止','DNS 유출 방지','Защита DNS','Anti-fugas DNS','Anti-fuite DNS','DNS-Schutz','Anti-vazamento DNS','Anti-perdita DNS','منع تسرب DNS','جلوگیری از نشت DNS','DNS sızıntı önleme'],
  'interface': ['界面','介面','Interface','インターフェース','인터페이스','Интерфейс','Interfaz','Interface','Oberfläche','Interface','Interfaccia','الواجهة','رابط کاربری','Arayüz'],
  'advanced': ['高级与订阅备份','進階與訂閱備份','Advanced & backup','詳細とバックアップ','고급 및 백업','Дополнительно','Avanzado y copia','Avancé et sauvegarde','Erweitert & Backup','Avançado e backup','Avanzate e backup','متقدم والنسخ الاحتياطي','پیشرفته و پشتیبان','Gelişmiş ve yedek'],
  'about': ['关于','關於','About','概要','정보','О программе','Acerca de','À propos','Info','Sobre','Informazioni','حول','درباره','Hakkında'],
  'language': ['语言','語言','Language','言語','언어','Язык','Idioma','Langue','Sprache','Idioma','Lingua','اللغة','زبان','Dil'],
  'dark': ['深色','深色','Dark','ダーク','다크','Тёмная','Oscuro','Sombre','Dunkel','Escuro','Scuro','داكن','تیره','Koyu'],
  'light': ['浅色','淺色','Light','ライト','라이트','Светлая','Claro','Clair','Hell','Claro','Chiaro','فاتح','روشن','Açık'],
  'themeColor': ['主题色','主題色','Theme color','テーマカラー','테마 색상','Цвет темы','Color del tema','Couleur du thème','Designfarbe','Cor do tema','Colore tema','لون السمة','رنگ قالب','Tema rengi'],
  'diagnosticLog': ['诊断日志','診斷日誌','Diagnostic log','診断ログ','진단 로그','Диагностический журнал','Registro de diagnóstico','Journal de diagnostic','Diagnoseprotokoll','Log de diagnóstico','Registro diagnostico','سجل التشخيص','گزارش تشخیصی','Tanı günlüğü'],
  'autoProbe': ['30 分钟定时探测','30 分鐘定時探測','Probe every 30 min','30分ごとに探測','30분마다 탐지','Проверка каждые 30 мин','Sondeo cada 30 min','Sondage toutes les 30 min','Alle 30 Min. prüfen','Sondagem a cada 30 min','Controllo ogni 30 min','فحص كل 30 دقيقة','بررسی هر ۳۰ دقیقه','30 dakikada bir yoklama'],
  'viewLog': ['查看日志','查看日誌','View log','ログを見る','로그 보기','Просмотр журнала','Ver registro','Voir le journal','Protokoll ansehen','Ver log','Vedi registro','عرض السجل','مشاهده گزارش','Günlüğü gör'],
  'exportLog': ['导出脱敏日志','匯出脫敏日誌','Export log','ログを書き出す','로그 내보내기','Экспорт журнала','Exportar registro','Exporter le journal','Protokoll exportieren','Exportar log','Esporta registro','تصدير السجل','خروجی گزارش','Günlüğü dışa aktar'],
  'checkUpdate': ['检查更新','檢查更新','Check for updates','更新を確認','업데이트 확인','Проверить обновления','Buscar actualizaciones','Vérifier les mises à jour','Nach Updates suchen','Verificar atualizações','Controlla aggiornamenti','التحقق من التحديثات','بررسی به‌روزرسانی','Güncellemeleri denetle'],
  'connect': ['连接','連接','Connect','接続','연결','Подключить','Conectar','Connecter','Verbinden','Conectar','Connetti','اتصال','اتصال','Bağlan'],
  'disconnect': ['断开','中斷','Disconnect','切断','연결 해제','Отключить','Desconectar','Déconnecter','Trennen','Desconectar','Disconnetti','قطع الاتصال','قطع اتصال','Bağlantıyı kes'],
  'speedTest': ['测速','測速','Speed test','速度測定','속도 측정','Замер скорости','Prueba de velocidad','Test de vitesse','Geschwindigkeitstest','Teste de velocidade','Test di velocità','اختبار السرعة','تست سرعت','Hız testi'],
};

/// 取译文；未知语言/键回退简体中文原键文案或键名。
String tr(String languageCode, String key) {
  final row = _table[key];
  if (row == null) return key;
  final i = appLanguages.indexWhere((l) => l.code == languageCode);
  return row[i < 0 ? 0 : i];
}
