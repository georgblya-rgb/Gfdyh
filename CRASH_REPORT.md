# CRASH_REPORT — APK вылетает при запуске (Poco X6 Pro, HyperOS)

Дата: 2027-01-01. Симптом: логотип Godot → тишина → принудительное
закрытие. Телефон пользователя: Poco X6 Pro (Dimensity 8300-Ultra,
Mali-G615, HyperOS; версию Android уточнить из logcat с телефона).

## Какой APK упал

Последние сборки ветки `arena/423f7cd2-gfdyh`:
- builds-45, run 53133057511, коммит fe8bb88 («package/signed=true»).
- builds-44, run 53132035236, коммит 28f3710 (apksigner-фикс).
- builds-43, run 53131216698 — неподписанный (NO_CERTIFICATES), не ставится.

Проверено по репозиторию/CI (сам APK из песочницы не скачать — blob-хост
артефактов даёт EOF, честно фиксирую):
- Архитектура: только arm64-v8a (armeabi-v7a=false) — для Poco ок.
- Подпись: постоянная тестовая debug; CI проверяет `apksigner verify`.
- Рендерер Android: Mobile (Vulkan). Десктоп: Forward+.
- Ресурсы в APK: экспорт `all_resources`; модели/текстуры едут импортом
  Godot (CI-импорт проходит, сценный тест спавнит зверей headless).

## Что сделано сразу (заморозка этапа 3 флагами)

- `scripts/feature_flags.gd` + `features.cfg`: выключатели pbr,
  terrain_noise, glow, volumetric, light_shafts, ambient_particles,
  blood_burst, color_moods, animal_models. Дефолты — всё вкл.
- Boot-лог: user://boot.log, этапы env/world/village/animals/MENU_OK,
  зеркалится в logcat строкой `BOOT: ...`. На телефоне файл:
  /sdcard/Android/data/ru.hunt3d.village/files/boot.log
- Безопасный режим: если прошлый запуск не дошёл до MENU_OK (маркер
  boot_marker.txt), следующий старт глушит всё тяжёлое этапа 3 и
  форсит качество Low + тост «Безопасный режим после сбоя».
- CI: job «Emulator boot check» — x86_64 APK (пресет «Android Emulator»)
  на android-emulator-runner API 34: установка, запуск, 60 с, скриншот,
  logcat, boot.log. КРАСНЕЕТ при падении процесса, отсутствии MENU_OK
  или FATAL/SIGSEGV/SCRIPT ERROR в logcat. Артефакт
  emulator-diagnostics-<N>. Bisect — dispatch-вход emulator_flags.

## Гипотезы (проверяются прогонами эмулятора с флагами)

1. Mali/Vulkan: первый кадр компилирует шквал новых шейдеров
   (triplanar+PBR террейн, скининг 10 моделей, частицы, bloom) →
   долгая фриза/ANR-килл при старте. Флаги: все-на-On против групп.
2. Память: синхронный _ready — мир+прогрузка 120 м+деревня+26 зверей
   до первого кадра; boot.log покажет, на каком этапе смерть.
3. Потоки: WorkerThreadPool чанков — этап 2, на телефоне работал;
   но перепроверить, если эмулятор упадёт и с флагами off.
4. Ресурсы: .gltf/.glb импорт в CI ок; рантайм-загрузка на устройстве —
   если boot.log остановится на animals_done до него.
5. Сейф: чистый старт против с данными пользователя — маркер/сейф.

Эмулятор (x86_64, SwiftShader) может НЕ повторить Mali-падение —
тогда решающий артефакт — boot.log/logcat с телефона пользователя
(инструкция в ответе). Запуск на телефоне не считаю проверенным,
пока пользователь не подтвердит.

## Прогоны
- Run 53134989203 (коммит 094c535): тесты/экспорт success; emulator-job
  failure x2 (rerun): «Timeout waiting for emulator to boot» — эмулятор
  не стартовал на раннере (инфраструктура, не приложение). Фикс:
  Enable KVM шаг + target default + emulator-boot-timeout 1200.
- Ревью кода старта: синхронная прогрузка чанков 120 м в _ready
  (world_builder.build -> preload_chunks_around, ~55 чанков на главном
  потоке до первого кадра) + синхронный спавн 26 зверей с загрузкой
  внешних моделей. Гипотеза: долгая блокировка старта/первого кадра
  на телефоне. Фикс: прогрузка только бюджетным стримом от фокуса;
  спавн — герой в _ready, остальные потоково по 2/кадр после меню.
  Тесты обновлены под потоковый старт (poll по кадрам).
- Диагностический OpenGL APK: job diagnostic (dispatch build_diag=true):
  рендер gl_compatibility, все флаги этапа 3 выкл, подпись та же.


(заполняется по ходу: run + комбинация флагов + boot.log итог)

## Эмулятор: краш воспроизведён (2027-01-01)

- Run 53148096197 (все флаги ВКЛ) и 53148122321 (dispatch «всё ВЫКЛ»,
  но флаги в логе все true — вход emulator_flags не применился, чиню
  диагностикой env): обе сборки умирают одинаково.
- Доказательство из logcat: `Fatal signal 11 (SIGSEGV), code 2
  (SEGV_ACCERR) in tid (AudioTrack)` через ~1.2 с после BOOT
  `world_done`, до `village_done`. Графика/модели этапа 3 ни при чём
  (краш в аудиотреде ядра; BOOT-строки это показывают).
- Оговорка: первый эмуляторный запуск шёл с `-no-audio` — сам мог
  ломать AAudio HAL эмулятора. Убран; добавлен флаг `audio`
  (Sfx полностью глушится) для bisect: dispatch audio=false.
- Инфра-эпопея эмулятора закрыта: KVM-шаг, ручной AVD, фикс
  [preset.2.options] (дубль секции путал архитектуры!), явный путь
  бинаря, pgrep по qemu-system.
