# Исследование Hassle Online

## Установленная сборка

- Лаунчер сообщает версию игры 2.1.6.8 в `.hassle-patcher/installed.json`.
- `HassleOnline.log` фиксирует Unreal Engine **5.8.4-0+UE5**, Win64 Shipping. `UE4SS.log` фиксирует **UE4SS 4.0.0 Experimental**, SHA `23dd3b17`, и **Lua 5.4** при загрузке старого мода.
- SDK-каталог найден под `ue4ss/UE4SS_SDK_Backends`. На момент исследования он пуст. Путь `D:\UE4SS_SDK_Backends` отсутствует.
- В текущем журнале UE4SS успешно установлен EngineTick. Хуки загрузки карты и LocalPlayer Exec выключены, установка ProcessConsoleExec завершается ошибкой. Для переходов между картами подходит редкая проверка мира локального игрока из таймера EngineTick. [Таймеры UE4SS](https://docs.ue4ss.com/v4.0.0/lua-api/global-functions/delayedactions.html)

## Старый мод

Файл `Mods/Mods/Scripts/main.lua` размером 93 068 байт разобран как байткод Lua 5.4 без исполнения. SHA-256 `787CB6381804562D88ACCA7F331D0B218B8F0F96535C918EFE455040041C1BBB`.

- В ветках атмосферы используются `WorldEnvironmentActor`, `ExponentialHeightFogComponent`, `FogDensity` и `SetFogDensity`. Другие ветки старого мода могут менять тот же компонент через свои пресеты. Новый контроллер отслеживает значение, которое он записал, чтобы уступить при изменении извне.
- Установленный HMC принимает команды из чата в `cmd/cmd.min.js`. Дополнение `HassleDrawDistanceChat_9_P` добавляет `/fd`, `/dist`, `/sky` и `/colormod` к локальному обработчику HMC. Lua читает сообщения `HDDCMD` из Gameface и отвечает через `ChatMessageAdded`. В автономном `Main` на D3D11/ES3.1 команда `/fd 68`, введённая через F6, появилась в чате и сохранилась после перезапуска. [События Gameface](https://docs.coherent-labs.com/unreal-gameface/integration/ui-scripting/jsinteractions/)
- Старый мод содержит имена CVar. Их присутствие в байткоде помогает составить список для проверки во время работы игры.
- В Shipping-сборке локальное уведомление о сохранённом снимке экрана вызывает событие Gameface `ChatMessageAdded` со строкой текста и цветом `BEBEBE`. Мод использует этот вызов один раз после загрузки интерфейса `Main`. [События Gameface](https://docs.coherent-labs.com/unreal-gameface/integration/ui-scripting/jsinteractions/)

## Дальняя геометрия

| Наблюдение | Что подтверждено |
|---|---|
| `/Game/Maps/Main` | Журнал запущенной игры подтвердил `WorldPartitionRuntimeHashSet`, сетки `MainGrid` (350 м), `TimedObjects` (1000 м), `HLOD_0` (1000 м) и ячейки с `bIsHLOD=true`. Журнал также фиксирует переходы производительности стриминга до Critical и Immediate при обычной игре. |
| `r.ViewDistanceScale` | В свежем журнале читается и меняется. По проверке пользователя эффект преимущественно заметен на небольших объектах. |
| `r.HLOD`, `r.HLOD.DistanceScale` | В журнале от 10 декабря команды отклонены как неизвестные и при записи 0, и при записи 1. |
| `r.HLOD.DistanceOverride`, `r.HLOD.DistanceOverrideScale`, `r.HLOD.MaximumLevel` | На стартовой карте Shipping считаны `DistanceOverride=0.0` и `MaximumLevel=-1`. `DistanceOverrideScale` вернул пустое значение. Влияние на `LODActor` и видимость крупных объектов пока не установлено. |
| `wp.Runtime.HLOD` | Имя есть в бинарнике. Документация описывает консольную команду для включения и выключения загрузки и отображения HLOD. Вызов команды не проверялся. |
| `wp.Runtime.OverrideRuntimeSpatialHashLoadingRange` | Имя есть в бинарнике. Команда применима к Spatial Hash. Основная карта использует Hash Set. |
| `wp.Runtime.OverrideRuntimeLoadingRange` | Точное имя отсутствует в Shipping EXE. Epic указывает на недоступность этой команды для Hash Set в Shipping. |
| Landscape, Static Mesh LOD, Distance/Occlusion Culling | Изменяют детализацию или отображение загруженной геометрии. Для дальних зданий нужны экземпляры целевых объектов, подтверждённые лимиты и снимки одной сцены до и после. |
| Texture Streaming | Управляет мипами и использованием видеопамяти. Увеличение пула не подтверждает загрузку дальних зданий. |

Дистанции перехода HLOD, загрузки HLOD, загрузки оригинальных ячеек и отображения уже загруженных компонентов проверяются отдельно. [World Partition](https://dev.epicgames.com/documentation/en-us/unreal-engine/world-partition-in-unreal-engine) · [HLOD](https://dev.epicgames.com/documentation/en-us/unreal-engine/world-partition-hierarchical-level-of-detail-in-unreal-engine) · [CVar Unreal](https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-engine-console-variables-reference)

`/dist` изменяет радиус существующей формы локального источника стриминга. Для формы, привязанной к сеткам, масштабируется `LoadingRangeScale`, для формы с заданным радиусом масштабируется `Radius`. Значение после записи сверяется через `GetStreamingSourceShapes`. [Формы источника стриминга](https://dev.epicgames.com/documentation/unreal-engine/API/Runtime/Engine/FStreamingSourceShape) · [GetStreamingSourceShapes](https://dev.epicgames.com/documentation/unreal-engine/API/Runtime/Engine/APlayerController/GetStreamingSourceShapes)

`DFL Editor by Dapo Show.cs` разобран как CLEO-байткод. `/dd` задаёт дальность, `/fd` задаёт начало тумана, `/ld` меняет LOD. В приложенном INI заданы `Distance=300`, `Fog=0`, `Lods=222`. В Hassle начальная точка и плотность тумана рассчитываются по `Fog.referenceDistance`. В D3D11/ES3.1 при `/fd 100` рендерер использует плотность 0.862 и начало 50.4 м как при `/dist 1`, так и при `/dist 100`.

## Небо

- В `skyboxes.txd` обнаружена `stars_1` из Real Skybox by Junior_Djjr. Текстура переведена в панораму 4096×2048 по UV исходного `skybox.dff` и скомпонована на сером фоне.
- На `ScreenShot00069.png` градиент серой панорамы усиливался туманом у горизонта. `gray.png` теперь содержит только RGB 128/128/128. `/sky color` меняет оттенок этой заливки через параметр материала.
- Панорамы загружаются в `Texture2D` и отображаются на процедурной сфере с эквидистантными UV. В D3D11/ES3.1 штатная разметка `SM_SkySphere` показывала в основном нижнюю часть синей текстуры. Новый купол рисует видимую часть панорамы, меняет центр вслед за камерой и временно отсекает туман перед сферой. [Импорт Texture2D](https://dev.epicgames.com/documentation/en-us/unreal-engine/BlueprintAPI/Rendering/ImportFileasTexture2D)
- Пока панорама активна, мод проверяет видимость штатного купола, состояние атмосферы и цвет дымки на каждом тике. `/sky reset` открывает штатный купол и восстанавливает последние настройки тумана и света.
- `/sky use` выбирает локальную PNG. `sky_profiles.lua` сохраняет выбор цвета, панорамы или сброс в `sky-selection.txt` и читает его при запуске.

- В автономном `Main` на D3D11/ES3.1 проверены отрисовка `/sky blue` и `/sky gray` и возврат игрового неба через `/sky reset`.

## Таймцикл

- `timecyc.dat`, `timecyc.aaa` и `timecyc.tmp` из папки Радмира побайтно совпадают. В `timecyc.dat` 23 режима по восемь ключевых часов с 52 числовыми полями в строке. Среди них цвета верхней и нижней границ неба, освещения, солнца, воды, параметры дымки и дальности. Встречаются величины `FogSt` больше `FarClp`, например `65514` при `800` в 06:00 в `EXTRASUNNY_LA`, поэтому дальности из файла не переносятся напрямую. [Формат GTA TimeCyc](https://www.grandtheftwiki.com/TimeCyc_Definition)
- `realskybox/skyboxes.dat` сопоставляет погодным режимам имена текстур и отдельно задаёт ночное небо. В `skyboxes.txd` 13 нативных текстур, `skybox.dff` задаёт геометрию купола, а `17.png` и `21.png` имеют пропорции 16:9. Таймцикл Hassle использует собственную панораму и аналогичную разбивку суток на ключевые часы.
- `timecycle.lua` читает `config/timecycle.txt` и интерполирует значения в том числе через полночь. `/sky cycle` считывает `GetTimeOfDay()` у `WorldEnvironmentActor`. Цвет панорамы, свет солнца и свет неба применяются на клиенте. `/sky reset` или переход на другой пресет возвращает последние значения света игры. [Day Sequence Actor](https://dev.epicgames.com/documentation/unreal-engine/API/Plugins/DaySequence/ADaySequenceActor)

## Горизонт и синяя ночь

- На `ScreenShot00073.png` тонкая полоса видна у горизонта. В D3D11/ES3.1 отключение отрисовки `WaterMesh` убрало её в диагностическом кадре. Отдельная сфера радиусом 2 км закрывает дальний край воды в кадре. [Дальняя сетка океана](https://dev.epicgames.com/documentation/en-us/unreal-engine/water-body-actors-in-unreal-engine?application_version=5.8)
- Оригинальная панорама `assets/sky/blue.png` 1774×887 создана встроенным ImageGen. Синий скрин служил ориентиром по палитре и облакам, розовый по длине перехода до горизонта. Цвет дымки взят из середины панорамы (`#8B8FC1`).

```text
Use case: photorealistic-natural. Asset type: original seamless 360-degree equirectangular sky texture for a 3D game's sky sphere, 2:1 canvas. Reference 1 is only mood guidance for its midnight indigo, small stars and lavender clouds. Reference 2 is only guidance for its long soft transition at the horizon. Create a new sky only, with independent cloud shapes and star positions. A realistic blue-hour sky with a deep graphite-indigo zenith, fine scattered stars and low, soft silver-blue and lilac clouds. Colors deepen gradually upward. The sky fades very smoothly through a wide blue-lavender haze into a pale, muted bluish-lilac color at the equator. The equator is exactly halfway down the texture and is an invisible transition, with no drawn line. The entire lower half is the same softly lit atmospheric haze as the equator, close to RGB 163,170,196, with very little detail or variation. No land, water, mountains, trees, road, buildings, sun disk, moon disk, characters, HUD, logos, letters or borders. The far left and right edges must meet at the same cloud, atmosphere and star values when wrapped. Cloud detail is concentrated in mid elevations above the equator with plenty of clear indigo sky. Natural photographic atmosphere with smooth tonal ramps, no posterization.
```

## ColorMod

- `colormod.asi` из Радмира использует Direct3D 9 и компилирует `colormod.fxc`. В шейдере `Chroma` задаёт вес насыщенности, `GammaR/G/B` задаёт степень, затем `ContrastR/G/B` и `BrightnessR/G/B` действуют по каналам. В приложенном INI `Chroma=0.28`, гамма `0.85`, контраст `0.92`, яркость `-0.01`, Bloom отключён.
- `colormod.lua` читает INI и записывает насыщенность, гамму, контраст и смещение яркости в активный глобальный `PostProcessVolume` карты. На D3D11/ES3.1 отдельный `PostProcessComponent` принимал значения без изменения кадра. Включение `Chroma=0` через активный объём обесцветило кадр. `/colormod off` восстанавливает параметры объёма. [FPostProcessSettings](https://dev.epicgames.com/documentation/unreal-engine/API/Runtime/Engine/FPostProcessSettings?application_version=5.8)

## Проверки

- В обновлённом игровом журнале `08:35:01Z` мод зафиксировал, что игра заменила плотность, начало тумана и оба параметра объёмного тумана. Первая команда изменения дальности прошла в `08:35:38Z`. Мод проверяет отслеживаемые свойства каждые 500 мс и сразу после `/dist`, восстанавливает выбранный уровень и запоминает последние значения игры для сброса.
- При `/dist 5` ближайшая сетка `Main` получает радиус примерно 136 м. В автономном запуске число активных ячеек сократилось с 224 до 174 после стриминга. В D3D11/ES3.1 проверены радиусы 120 и 525 м при одинаковом тумане 100%. [Exponential Height Fog](https://dev.epicgames.com/documentation/unreal-engine/exponential-height-fog-in-unreal-engine)
- В автономном запуске `Main` выбранная панорама восстановилась через 16,9 мс после имитации смены погоды. Проверка выполнена с NullRHI.
- Тесты Lua 5.4 проверяют команды, восстановление состояния и повторное применение тумана после внешних изменений. `visual-settings.txt` хранит значения тумана, дальности и переключателя ColorMod. `sky-selection.txt` хранит выбранное небо.
