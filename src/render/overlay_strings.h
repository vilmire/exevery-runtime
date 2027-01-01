/* Copyright 2026 Exevery */
/* The overlay's words in the languages of the app, in the app's wording for
   the same settings. One line a string: en, ko, ja, zh-Hans, zh-Hant, de, fr,
   es, pt-BR, ru. */
#define OV_N_LOCALES 10
#define OV_STRINGS(S) \
  S(NAV, "Tab group · F ★ · J next ★", "Tab 분류 · F ★ · J 다음 ★", "Tab 分類 · F ★ · J 次の★", "Tab 分类 · F ★ · J 下一个★", "Tab 分類 · F ★ · J 下一個★", "Tab Gruppe · F ★ · J nächster ★", "Tab groupe · F ★ · J ★ suivant", "Tab grupo · F ★ · J siguiente ★", "Tab grupo · F ★ · J próximo ★", "Tab группа · F ★ · J след. ★") \
  S(PROFILE_RESET, "⌫ Reset game profile", "⌫ 게임 프로필 초기화", "⌫ ゲーム設定をリセット", "⌫ 重置游戏配置", "⌫ 重設遊戲設定檔", "⌫ Spielprofil zurücksetzen", "⌫ Réinitialiser le profil du jeu", "⌫ Restablecer perfil del juego", "⌫ Redefinir perfil do jogo", "⌫ Сбросить профиль игры") \
  S(CONFIRM_RESET, "⌫ again to confirm · Esc to cancel", "다시 ⌫ 확인 · Esc 취소", "もう一度 ⌫ で確定 · Esc で取消", "再按 ⌫ 确认 · Esc 取消", "再按 ⌫ 確認 · Esc 取消", "Erneut ⌫ bestätigen · Esc abbrechen", "⌫ à nouveau pour confirmer · Esc annuler", "⌫ de nuevo para confirmar · Esc cancelar", "⌫ novamente para confirmar · Esc cancelar", "Ещё раз ⌫ для сброса · Esc отмена") \
  S(SAVE_FAILED, "Could not save. Try again.", "저장하지 못했습니다. 다시 시도하세요.", "保存できません。再試行してください。", "保存失败，请重试。", "儲存失敗，請重試。", "Speichern fehlgeschlagen. Erneut versuchen.", "Échec de l’enregistrement. Réessayez.", "No se pudo guardar. Vuelve a intentarlo.", "Não foi possível salvar. Tente de novo.", "Не удалось сохранить. Повторите попытку.") \
  S(CONTROLS, "Input", "입력", "入力", "输入", "輸入", "Eingabe", "Entrées", "Entrada", "Entrada", "Ввод") \
  S(MAC_TEMP, "CPU / GPU temperature", "CPU / GPU 온도", "CPU / GPU 温度", "CPU / GPU 温度", "CPU / GPU 溫度", "CPU-/GPU-Temperatur", "Température CPU / GPU", "Temperatura CPU / GPU", "Temperatura CPU / GPU", "Температура CPU / GPU") \
  S(MAC_CLOCK, "GPU frequency", "GPU 클럭", "GPU 周波数", "GPU 频率", "GPU 時脈", "GPU-Takt", "Fréquence GPU", "Frecuencia de GPU", "Frequência da GPU", "Частота GPU") \
  S(MAC_POWER, "GPU power", "GPU 전력", "GPU 消費電力", "GPU 功耗", "GPU 功耗", "GPU-Leistung", "Puissance GPU", "Potencia de GPU", "Potência da GPU", "Мощность GPU") \
  S(MAC_RAM, "Memory in use", "메모리 사용량", "使用中のメモリ", "已用内存", "記憶體用量", "Belegter Speicher", "Mémoire utilisée", "Memoria en uso", "Memória em uso", "Занято памяти") \
  S(MAC_HEAT, "Thermal pressure", "발열 상태", "熱負荷", "热压力", "熱壓力", "Wärmebelastung", "État thermique", "Estado térmico", "Estado térmico", "Нагрев") \
  S(MAC_CPU_CLOCK, "CPU clock (P / E)", "CPU 클럭 (P / E)", "CPU 周波数 (P / E)", "CPU 频率 (P / E)", "CPU 時脈 (P / E)", "CPU-Takt (P / E)", "Fréquence CPU (P / E)", "Frecuencia de CPU (P / E)", "Frequência da CPU (P / E)", "Частота CPU (P / E)") \
  S(MAC_CPU_POWER, "CPU / chip power", "CPU / 칩 전력", "CPU / チップ消費電力", "CPU / 芯片功耗", "CPU / 晶片功耗", "CPU-/Chip-Leistung", "Puissance CPU / puce", "Potencia CPU / chip", "Potência CPU / chip", "Мощность CPU / чипа") \
  S(MAC_GPU_MEMORY, "GPU memory in use", "GPU 메모리 사용량", "使用中の GPU メモリ", "已用 GPU 内存", "GPU 記憶體用量", "Belegter GPU-Speicher", "Mémoire GPU utilisée", "Memoria GPU en uso", "Memória da GPU em uso", "Занято памяти GPU") \
  S(MAC_SWAP, "Swap / compressed memory", "스왑 / 압축 메모리", "スワップ / 圧縮メモリ", "交换 / 压缩内存", "交換 / 壓縮記憶體", "Swap / komprimiert", "Swap / mémoire compressée", "Swap / memoria comprimida", "Swap / memória comprimida", "Подкачка / сжатая память") \
  S(MAC_PRESSURE, "Memory pressure", "메모리 압력", "メモリプレッシャー", "内存压力", "記憶體壓力", "Speicherdruck", "Pression mémoire", "Presión de memoria", "Pressão da memória", "Нагрузка на память") \
  S(MAC_NOMINAL, "Nominal", "정상", "正常", "正常", "正常", "Normal", "Normal", "Normal", "Normal", "В норме") \
  S(MAC_FAIR, "Moderate", "보통", "中程度", "中等", "中等", "Mäßig", "Modéré", "Moderado", "Moderado", "Умеренный") \
  S(MAC_SERIOUS, "Serious", "높음", "高い", "较高", "偏高", "Hoch", "Élevé", "Alto", "Alto", "Сильный") \
  S(MAC_CRITICAL, "Critical", "매우 높음", "非常に高い", "严重", "嚴重", "Kritisch", "Critique", "Crítico", "Crítico", "Критический") \
  S(RECIPE, "Program recipe", "프로그램 레시피", "プログラムのレシピ", "程序配方", "程式配方", "Programmrezept", "Recette du programme", "Receta del programa", "Receita do programa", "Рецепт программы") \
  S(RECIPE_SAVED, "Saved", "저장됨", "保存済み", "已保存", "已儲存", "Gespeichert", "Enregistré", "Guardado", "Salvo", "Сохранено") \
  S(RECIPE_HELP, "← → Preview · Enter/A Save · Restart to apply", "← → 미리보기 · Enter/A 저장 · 재시작 후 적용", "← → プレビュー · Enter/A 保存 · 再起動後に適用", "← → 预览 · Enter/A 保存 · 重启后生效", "← → 預覽 · Enter/A 儲存 · 重新啟動後生效", "← → Vorschau · Enter/A Speichern · Neu starten", "← → Aperçu · Entrée/A Enregistrer · Redémarrer", "← → Vista previa · Enter/A Guardar · Reiniciar", "← → Prévia · Enter/A Salvar · Reiniciar", "← → Просмотр · Enter/A Сохранить · Перезапустить") \
  S(LATENCY, "Low latency", "저지연", "低遅延", "低延迟", "低延遲", "Niedrige Latenz", "Faible latence", "Baja latencia", "Baixa latência", "Низкая задержка") \
  S(GAME_FPS, "Game FPS", "게임 FPS", "ゲーム FPS", "游戏 FPS", "遊戲 FPS", "Spiel-FPS", "FPS du jeu", "FPS del juego", "FPS do jogo", "FPS игры") \
  S(RENDER_SCALE, "Render scale", "렌더링 배율", "レンダリング倍率", "渲染比例", "渲染比例", "Renderskalierung", "Échelle de rendu", "Escala de renderizado", "Escala de renderização", "Масштаб рендеринга") \
  S(QUEUE, "DX11 queue", "DX11 대기 프레임", "DX11 キュー", "DX11 队列", "DX11 佇列", "DX11-Warteschlange", "File DX11", "Cola DX11", "Fila DX11", "Очередь DX11") \
  S(PICTURE, "Picture scaling", "화면 확대 방식", "画像の拡大方法", "画面缩放", "畫面縮放", "Bildskalierung", "Mise à l’échelle", "Escalado de imagen", "Escala da imagem", "Масштабирование") \
  S(LIMIT, "All games · FPS", "공통 FPS", "共通 FPS", "全局 FPS", "共用 FPS", "Alle Spiele · FPS", "Tous les jeux · FPS", "Todos · FPS", "Todos · FPS", "Все игры · FPS") \
  S(MODE, "Game Mode", "게임 모드", "ゲームモード", "游戏模式", "遊戲模式", "Spielmodus", "Mode Jeu", "Modo de juego", "Modo de Jogo", "Игровой режим") \
  S(MEMORY, "VRAM", "그래픽 메모리", "グラフィックメモリ", "显存", "顯示記憶體", "Grafikspeicher", "Mémoire vidéo", "Memoria gráfica", "Memória gráfica", "Видеопамять") \
  S(SHADER, "Shader memory", "셰이더 메모리", "シェーダーメモリ", "着色器内存", "著色器記憶體", "Shader-Speicher", "Mémoire des shaders", "Memoria de sombreadores", "Memória de shaders", "Память шейдеров") \
  S(MOUSE, "Lock cursor", "커서 가두기", "カーソル固定", "锁定光标", "鎖定游標", "Cursor sperren", "Bloquer le pointeur", "Bloquear cursor", "Prender cursor", "Захват мыши") \
  S(DPI, "High DPI", "고해상도 표시", "高 DPI", "高 DPI", "高 DPI", "Hohe Pixeldichte", "Haute résolution", "PPP altos", "DPI alto", "Высокий DPI") \
  S(PAD, "Controller", "컨트롤러", "コントローラー", "手柄", "控制器", "Controller", "Manette", "Mando", "Controle", "Геймпад") \
  S(MAP, "Controller mapping", "컨트롤러 매핑", "パッド割り当て", "手柄映射", "控制器映射", "Pad-Zuordnung", "Mappage manette", "Mapeo del mando", "Mapeamento", "Раскладка геймпада") \
  S(LAUNCHER_MOUSE, "Pad mouse · launcher", "런처 패드 마우스", "ランチャーでマウス", "启动器手柄鼠标", "啟動器手把滑鼠", "Pad-Maus im Starter", "Souris du lanceur", "Ratón en lanzador", "Mouse no iniciador", "Мышь в лаунчере") \
  S(SHORTCUT, "HUD shortcut", "HUD 단축키", "HUD ショートカット", "HUD 快捷键", "HUD 快速鍵", "HUD-Kürzel", "Raccourci HUD", "Atajo HUD", "Atalho HUD", "Клавиши HUD") \
  S(WINDOW, "Window size", "창 크기", "ウインドウサイズ", "窗口大小", "視窗大小", "Fenstergröße", "Taille de la fenêtre", "Tamaño de ventana", "Tamanho da janela", "Размер окна") \
  S(ASPECT, "Aspect ratio", "화면 비율", "縦横比", "宽高比", "長寬比", "Seitenverhältnis", "Format d’image", "Relación de aspecto", "Proporção da tela", "Соотношение сторон") \
  S(FILTER, "Screen filter", "화면 필터", "画面フィルター", "画面滤镜", "畫面濾鏡", "Bildfilter", "Filtre d’affichage", "Filtro de pantalla", "Filtro de tela", "Фильтр изображения") \
  S(GAME, "Game", "게임", "ゲーム", "游戏", "遊戲", "Spiel", "Jeu", "Juego", "Jogo", "Игра") \
  S(ENVIRONMENT, "All games", "모든 게임", "すべてのゲーム", "所有游戏", "所有遊戲", "Alle Spiele", "Tous les jeux", "Todos los juegos", "Todos os jogos", "Все игры") \
  S(ALWAYS, "Always", "항상", "常に", "始终", "一律", "Immer", "Toujours", "Siempre", "Sempre", "Всегда") \
  S(NATIVE, "As connected", "기기 그대로", "実際の機種", "原始型号", "原始型號", "Originalgerät", "Modèle d’origine", "Modelo original", "Modelo original", "Исходная модель") \
  S(SMOOTH, "Smooth", "부드럽게", "滑らか", "平滑", "平滑", "Weich", "Lisse", "Suave", "Suave", "Сглаживание") \
  S(SHARP, "Sharp pixels", "원본 픽셀", "ピクセルを保持", "保留像素", "保留像素", "Scharfe Pixel", "Pixels nets", "Píxeles nítidos", "Pixels nítidos", "Чёткие пиксели") \
  S(INTEGER, "Integer scaling", "정수배", "整数倍", "整数倍缩放", "整數倍縮放", "Ganzzahlig", "Échelle entière", "Escala entera", "Escala inteira", "Целочисленное") \
  S(STRETCH, "Stretch", "화면 채우기", "画面いっぱいに引き伸ばす", "拉伸填满屏幕", "延展填滿螢幕", "Strecken", "Étirer", "Estirar", "Esticar", "Растянуть") \
  S(LESS, "Lower", "적게", "少なめ", "较少", "較少", "Weniger", "Moins", "Menos", "Menos", "Меньше") \
  S(MORE, "Higher", "많이", "多め", "较多", "較多", "Mehr", "Plus", "Más", "Mais", "Больше") \
  S(FIRST, "Slowest shaders only", "가장 느린 셰이더만", "低速なシェーダーのみ", "仅最慢的着色器", "僅最慢的著色器", "Nur langsamste Shader", "Shaders les plus lents", "Solo los más lentos", "Só os mais lentos", "Только самые медленные") \
  S(FULLSCREEN, "Full screen", "전체 화면", "全画面", "全屏", "全螢幕", "Vollbild", "Plein écran", "Pantalla completa", "Tela cheia", "Полный экран") \
  S(UNLIMITED, "Unlimited", "제한 없음", "制限なし", "无限制", "無限制", "Unbegrenzt", "Illimité", "Sin límite", "Sem limite", "Без ограничений") \
  S(ACTIVE, "Active", "작동 중", "動作中", "生效中", "作用中", "Aktiv", "Actif", "Activo", "Ativo", "Активно") \
  S(COVERED, "Covered by another window", "다른 창에 가려짐", "別のウインドウが重なっています", "被其他窗口遮挡", "被其他視窗遮住", "Von anderem Fenster verdeckt", "Masqué par une autre fenêtre", "Otra ventana lo cubre", "Coberto por outra janela", "Перекрыто другим окном") \
  S(DISPLAY, "Display or HDR incompatible", "디스플레이 또는 HDR 미지원", "ディスプレイまたは HDR が非対応", "显示器或 HDR 不兼容", "顯示器或 HDR 不相容", "Display oder HDR inkompatibel", "Écran ou HDR incompatible", "Pantalla o HDR incompatible", "Tela ou HDR incompatível", "Несовместимый дисплей или HDR") \
  S(SLOW, "Low frame rate", "프레임 속도 부족", "フレームレートが低すぎます", "帧率过低", "影格率過低", "Niedrige Bildrate", "Fréquence trop basse", "Pocos FPS", "Baixa taxa de quadros", "Низкая частота кадров") \
  S(WAITING, "Waiting", "대기 중", "待機中", "等待中", "等候中", "Wartet", "En attente", "En espera", "Em espera", "Ожидание") \
  S(INACTIVE, "Game out of focus", "게임 비활성", "ゲームが非アクティブ", "游戏未获得焦点", "遊戲未取得焦點", "Spiel nicht im Fokus", "Jeu en arrière-plan", "Juego en segundo plano", "Jogo em segundo plano", "Игра не в фокусе") \
  S(CAPTURE, "Studio capture in progress", "Studio 캡처 중", "Studio でキャプチャ中", "Studio 正在捕获", "Studio 正在擷取", "Studio-Aufnahme läuft", "Capture Studio en cours", "Captura de Studio en curso", "Captura do Studio em andamento", "Идёт захват в Studio") \
  S(WINDOWED, "Window", "창 모드", "ウインドウ", "窗口", "視窗", "Fenster", "Fenêtre", "Ventana", "Janela", "Окно") \
  S(FAILED, "No image received", "화면 수신 실패", "映像なし", "未收到图像", "未收到影像", "Kein Bild empfangen", "Aucune image reçue", "No se recibió imagen", "Nenhuma imagem recebida", "Нет изображения") \
  S(FG_IDLE, "Automatic · idle", "자동 · 대기 중", "自動 · 待機中", "自动 · 空闲", "自動 · 閒置", "Automatisch · inaktiv", "Automatique · en veille", "Automático · en espera", "Automático · em espera", "Авто · ожидание") \
  S(FG_PAUSED, "Paused", "일시 정지", "一時停止中", "已暂停", "已暫停", "Pausiert", "En pause", "En pausa", "Pausado", "Приостановлено") \
  S(FG_GAME, "By the game", "게임이 생성", "ゲーム側で生成", "由游戏生成", "由遊戲產生", "Durch das Spiel", "Par le jeu", "Por el juego", "Pelo jogo", "Средствами игры") \
  S(FG_FAILED, "Failed", "실패", "失敗", "失败", "失敗", "Fehlgeschlagen", "Échec", "Error", "Falha", "Ошибка") \
  S(FG_SLOW, "Generation too slow", "생성 속도 부족", "生成速度が不足", "生成速度过慢", "產生速度過慢", "Erzeugung zu langsam", "Génération trop lente", "Generación demasiado lenta", "Geração muito lenta", "Генерация слишком медленная") \
  S(FG_START, "Starting", "시작 중", "開始中", "正在启动", "正在啟動", "Startet", "Démarrage", "Iniciando", "Iniciando", "Запуск") \
  S(SETTINGS, "Settings", "설정", "設定", "设置", "設定", "Einstellungen", "Réglages", "Ajustes", "Configurações", "Настройки") \
  S(RESOLUTION, "Game resolution", "게임 해상도", "ゲームの解像度", "游戏分辨率", "遊戲解析度", "Spielauflösung", "Résolution du jeu", "Resolución del juego", "Resolução do jogo", "Разрешение игры") \
  S(CUSTOM, "Custom", "직접 입력", "カスタム", "自定义", "自訂", "Benutzerdefiniert", "Personnalisée", "Personalizada", "Personalizada", "Вручную") \
  S(MONITOR, "Monitor default", "모니터 기본값", "ディスプレイの既定値", "显示器默认值", "顯示器預設值", "Monitorstandard", "Par défaut du moniteur", "Predeterminada", "Padrão do monitor", "Как у монитора") \
  S(SEEN_DISPLAY, "Display the game sees", "게임이 보는 모니터", "ゲームから見える画面", "游戏看到的显示器", "遊戲看到的顯示器", "Bildschirm für das Spiel", "Écran vu par le jeu", "Pantalla que ve el juego", "Tela vista pelo jogo", "Экран, видимый игре") \
  S(UPSCALING, "Game upscaling", "게임 업스케일링", "ゲームのアップスケール", "游戏超分辨率", "遊戲升頻", "Spiel-Upscaling", "Upscaling du jeu", "Reescalado del juego", "Upscaling do jogo", "Апскейлинг игры") \
  S(FIT, "Screen fit", "화면 맞춤", "画面に合わせる", "适应屏幕", "符合螢幕", "Bildanpassung", "Ajustement à l’écran", "Ajuste a pantalla", "Ajuste à tela", "Подгонка под экран") \
  S(FG, "Frame generation", "프레임 생성", "フレーム生成", "帧生成", "影格生成", "Bildgenerierung", "Génération d’images", "Generación de fotogramas", "Geração de quadros", "Генерация кадров") \
  S(MFX_SPATIAL, "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial", "MetalFX Spatial") \
  S(MFX_SCALE, "MetalFX scale", "MetalFX 배율", "MetalFX 倍率", "MetalFX 倍率", "MetalFX 倍率", "MetalFX-Skalierung", "Échelle MetalFX", "Escala de MetalFX", "Escala do MetalFX", "Масштаб MetalFX") \
  S(UNAVAILABLE, "Unavailable", "사용할 수 없음", "利用不可", "不可用", "無法使用", "Nicht verfügbar", "Indisponible", "No disponible", "Indisponível", "Недоступно") \
  S(AUTO, "Auto", "자동", "自動", "自动", "自動", "Auto", "Auto", "Auto", "Auto", "Авто") \
  S(ON, "On", "켬", "オン", "开启", "開啟", "Ein", "Oui", "Sí", "Sim", "Вкл.") \
  S(OFF, "Off", "끔", "オフ", "关闭", "關閉", "Aus", "Non", "No", "Não", "Выкл.") \
  S(NEXT_LAUNCH, "On next launch", "다음 실행부터", "次回起動から", "下次启动时", "下次啟動時", "Beim nächsten Start", "Au prochain lancement", "Al volver a abrir", "Na próxima abertura", "При следующем запуске") \
  S(NOT_ACTIVE, "On, not active", "켬 · 작동 안 함", "オン · 動作していません", "开启 · 未生效", "開啟 · 未生效", "Ein, nicht aktiv", "Activé, inactif", "Sí, sin actividad", "Sim, inativo", "Вкл., не активен") \
  S(POSITION, "Position", "위치", "位置", "位置", "位置", "Position", "Position", "Posición", "Posição", "Положение") \
  S(TOP_LEFT, "Top left", "왼쪽 위", "左上", "左上", "左上", "Oben links", "En haut à gauche", "Arriba a la izquierda", "Superior esquerdo", "Слева вверху") \
  S(TOP_RIGHT, "Top right", "오른쪽 위", "右上", "右上", "右上", "Oben rechts", "En haut à droite", "Arriba a la derecha", "Superior direito", "Справа вверху") \
  S(BOTTOM_LEFT, "Bottom left", "왼쪽 아래", "左下", "左下", "左下", "Unten links", "En bas à gauche", "Abajo a la izquierda", "Inferior esquerdo", "Слева внизу") \
  S(BOTTOM_RIGHT, "Bottom right", "오른쪽 아래", "右下", "右下", "右下", "Unten rechts", "En bas à droite", "Abajo a la derecha", "Inferior direito", "Справа внизу") \
  S(SIZE, "Size", "크기", "サイズ", "大小", "大小", "Größe", "Taille", "Tamaño", "Tamanho", "Размер") \
  S(SMALL, "Small", "작게", "小", "小", "小", "Klein", "Petite", "Pequeño", "Pequeno", "Мелкий") \
  S(MEDIUM, "Medium", "중간", "中", "中", "中", "Mittel", "Moyenne", "Medio", "Médio", "Средний") \
  S(LARGE, "Large", "크게", "大", "大", "大", "Groß", "Grande", "Grande", "Grande", "Крупный") \
  S(BACKGROUND, "Background", "배경", "背景", "背景", "背景", "Hintergrund", "Fond", "Fondo", "Fundo", "Фон") \
  S(FRAME_RATE, "Frame rate", "프레임 수", "フレームレート", "帧率", "影格率", "Bildrate", "Images par seconde", "Fotogramas por segundo", "Quadros por segundo", "Частота кадров") \
  S(HITCHES, "Hitches", "끊김", "カクつき", "卡顿", "卡頓", "Ruckler", "Saccades", "Tirones", "Engasgos", "Рывки") \
  S(GRAPH, "Frame time graph", "프레임 시간 그래프", "フレーム時間のグラフ", "帧时间图", "影格時間圖", "Frametime-Diagramm", "Graphique du temps d’image", "Gráfico del tiempo de fotograma", "Gráfico do tempo de quadro", "График времени кадра") \
  S(TIMES, "Frame time, 1% low", "프레임 시간 · 1% low", "フレーム時間 · 1% low", "帧时间 · 1% low", "影格時間 · 1% low", "Frametime · 1% low", "Temps d’image · 1% low", "Tiempo de fotograma · 1% low", "Tempo de quadro · 1% low", "Время кадра · 1% low") \
  S(LOAD, "CPU and GPU load", "CPU · GPU 사용률", "CPU · GPU 使用率", "CPU · GPU 使用率", "CPU · GPU 使用率", "CPU- und GPU-Last", "Charge CPU et GPU", "Uso de CPU y GPU", "Uso de CPU e GPU", "Загрузка CPU и GPU") \
  S(ENGINE, "Engine and runtime", "엔진 · 런타임", "エンジン · ランタイム", "引擎 · 运行时", "引擎 · 執行階段", "Engine und Laufzeit", "Moteur et runtime", "Motor y runtime", "Motor e runtime", "Движок и среда") \
  S(HELP, "↑↓ choose   ←→ change   esc close", "↑↓ 선택   ←→ 변경   esc 닫기", "↑↓ 選択   ←→ 変更   esc 閉じる", "↑↓ 选择   ←→ 更改   esc 关闭", "↑↓ 選擇   ←→ 變更   esc 關閉", "↑↓ wählen   ←→ ändern   esc schließen", "↑↓ choisir   ←→ modifier   esc fermer", "↑↓ elegir   ←→ cambiar   esc cerrar", "↑↓ escolher   ←→ mudar   esc fechar", "↑↓ выбор   ←→ изменить   esc закрыть") \
  S(TEMPORAL, "MetalFX Temporal", "MetalFX 시간 업스케일", "MetalFX 時間的拡大", "MetalFX 时域缩放", "MetalFX 時間升頻", "MetalFX Temporal", "MetalFX temporel", "MetalFX temporal", "MetalFX temporal", "MetalFX Temporal") \
  S(SHARPNESS, "MetalFX sharpness", "MetalFX 선명도", "MetalFX シャープネス", "MetalFX 锐度", "MetalFX 銳利度", "MetalFX-Schärfe", "Netteté MetalFX", "Nitidez de MetalFX", "Nitidez do MetalFX", "Резкость MetalFX") \
  S(STANDARD, "Standard", "표준", "標準", "标准", "標準", "Standard", "Standard", "Estándar", "Padrão", "Стандартная") \
  S(SHARPER, "Sharper", "선명하게", "強め", "更锐利", "更銳利", "Schärfer", "Plus net", "Más nítido", "Mais nítido", "Резче") \
  S(RESTART, "Restart the game and launcher to apply", "게임과 런처를 다시 실행하면 적용", "ゲームとランチャーの再起動後に反映", "重启游戏和启动器后生效", "重新啟動遊戲和啟動器後生效", "Spiel und Launcher neu starten", "Relancer le jeu et le lanceur", "Reinicia el juego y el lanzador", "Reinicie o jogo e o inicializador", "Перезапустите игру и лаунчер") \
  S(TEMPORAL_NOTE, "MetalFX Temporal · Restart game and launcher", "MetalFX Temporal · 게임과 런처 재실행", "MetalFX Temporal · ゲームとランチャーを再起動", "MetalFX Temporal · 重启游戏和启动器", "MetalFX Temporal · 重啟遊戲和啟動器", "MetalFX Temporal · Spiel und Launcher neu starten", "MetalFX Temporal · Relancer jeu et lanceur", "MetalFX Temporal · Reinicia juego y lanzador", "MetalFX Temporal · Reinicie jogo e inicializador", "MetalFX Temporal · Перезапустите игру и лаунчер") \
  S(VIEW, "HUD view", "HUD 표시", "HUD 表示", "HUD 显示", "HUD 顯示", "HUD-Ansicht", "Affichage HUD", "Vista del HUD", "Exibição do HUD", "Вид HUD") \
  S(ONE_LINE, "One line", "한 줄", "1 行", "单行", "單行", "Eine Zeile", "Une ligne", "Una línea", "Uma linha", "Одна строка") \
  S(FULL, "Detailed", "상세", "詳細", "详细", "詳細", "Detailliert", "Détaillé", "Detallada", "Detalhada", "Подробно") \
  S(METRICS, "Metrics", "표시 항목", "表示項目", "显示指标", "顯示項目", "Messwerte", "Mesures", "Métricas", "Métricas", "Показатели") \
  S(PERFORMANCE, "Performance", "성능", "パフォーマンス", "性能", "效能", "Leistung", "Performances", "Rendimiento", "Desempenho", "Производительность") \
  S(ALL, "All", "전체", "すべて", "全部", "全部", "Alle", "Tout", "Todo", "Tudo", "Все") \
  S(DEFAULT, "Default", "기본값", "既定", "默认", "預設", "Standard", "Défaut", "Predeterminado", "Padrão", "По умолчанию") \
  S(SESSION, "←→ change for this session", "←→ 이번 실행에만 적용", "←→ 今回のみ変更", "←→ 仅本次更改", "←→ 僅本次變更", "←→ Nur für diese Sitzung", "←→ Pour cette session", "←→ Solo esta sesión", "←→ Só nesta sessão", "←→ Только на этот сеанс") \
  S(HELP_RESOLUTION, "←→ presets   ↵ custom   ⌫ reset", "←→ 선택   ↵ 직접 입력   ⌫ 기본값", "←→ 選択   ↵ 入力   ⌫ 既定", "←→ 预设   ↵ 自定义   ⌫ 重置", "←→ 預設   ↵ 自訂   ⌫ 重設", "←→ Auswahl   ↵ Eingabe   ⌫ zurück", "←→ choisir   ↵ saisir   ⌫ rétablir", "←→ elegir   ↵ editar   ⌫ restaurar", "←→ escolher   ↵ editar   ⌫ repor", "←→ выбор   ↵ ввод   ⌫ сброс") \
  S(HELP_EDIT, "Enter save   esc cancel", "Enter 저장   esc 취소", "Enter 保存   esc キャンセル", "Enter 保存   esc 取消", "Enter 儲存   esc 取消", "Enter sichern   esc abbrechen", "Enter enregistrer   esc annuler", "Enter guardar   esc cancelar", "Enter salvar   esc cancelar", "Enter сохранить   esc отмена") \
  S(HELP_INVALID, "Like 1280x800 or 75%, within the main display", "1280x800이나 75%처럼, 모니터보다 크지 않게 입력", "1280x800 や 75% の形で、モニター以下に", "按 1280x800 或 75% 输入，不超过显示器", "以 1280x800 或 75% 輸入，不超過顯示器", "Wie 1280x800 oder 75%, höchstens so groß wie der Monitor", "Comme 1280x800 ou 75%, sans dépasser l’écran", "Como 1280x800 o 75%, sin superar la pantalla", "Como 1280x800 ou 75%, sem passar da tela", "В виде 1280x800 или 75%, не больше экрана") \
