# Спайк: форма редактора транзакции

Эталон вида — `spec/ui-controls-example.jpg` (чистый светлый UI: поля с тонкой
рамкой, выпадающие списки со стрелкой, дата с календарём, акцентная кнопка
действия и нейтральная отмена). Обязательные элементы управления: `TTyButton`,
`TTyEdit`, `TTyComboBox`, дата — `TTy*`-аналог `TDateEdit` (класс уточняется в спайке,
`spec/intent-ui-kit.md`).

## Стилистика референса и ограничения

- Референс задаёт **раскладку и плотность**, а не кастомную отрисовку: контролы
  из библиотеки TyControls, внешний вид — из темы; геометрия и типографика —
  `spec/UI.md`.
- Запреты `spec/UI.md` остаются в силе: без `OnPaint`, прямого BGRABitmap в форме,
  `BevelOuter`/`BevelInner` кроме `bvNone`, без иконок и картинок.
- Архетип «диалог» — `spec/UI-FORMS.md`:
  - строка `alTop 40` = поле 32 (`Constraints.MinHeight = 32`) + зазор 8;
  - подпись — `TLabel`, `alLeft`, `Width = 120`, `Layout = tlCenter`;
  - контрол — `alClient` строки;
  - внизу `pnlButtons` (`alBottom 40`): `[Отмена alRight]` и `[OK alRight]`;
  - `pnlError` (`alBottom 32`, `Visible = False`, `Font.Color = clDataNegative`),
    объявляется после `pnlButtons`.
- Компоновка — только в `.lfm`, код формы только заполняет данными.
- Выбор даты — контрол даты из библиотеки: маска `YYYY-MM-DD`, всплывающий
  календарь. В модели `occurred_on` — дата и время `YYYY-MM-DD HH:MM`
  (`TZ-portfolio.md`), время вводится отдельным контролом.

## Форма

```mermaid
flowchart TD
    Grid[TGridCard в UIMain] -->|DblClick / Enter / actEdit на строке операции| Edit[ShowModal:TFormTxEdit]
    Edit --> Body[pnlBody alClient BorderSpacing 16]
    Edit --> Buttons[pnlButtons alBottom 40]
    Edit --> Error[pnlError alBottom 32, clDataNegative]
    Body --> Rows[Строки: подпись 120 + контрол alClient]
    Rows --> Date[occurred_on: TTy* дата]
    Rows --> Kind[Тип: TTyComboBox Покупка/Продажа]
    Rows --> Coin[Монета: TTyComboBox]
    Rows --> Portfolio[Портфель: TTyComboBox]
    Rows --> Qty[Количество: TTyEdit]
    Rows --> Price[Цена: TTyEdit]
    Rows --> Cur[Валюта сделки: TTyComboBox + Курс: TTyEdit]
    Rows --> Fee[Комиссия: TTyEdit]
    Rows --> Note[Заметка: TTyEdit]
    Buttons --> Ok[btnOk Сохранить Default]
    Buttons --> Cancel[btnCancel Отмена Cancel]
```

- `Caption = 'Редактирование операции'`, `Position = poOwnerFormCenter`,
  `Scaled = True`, `Constraints.MinWidth = 420`, `Constraints.MinHeight = 440`.
  Шрифт — из темы, размер не задаётся.
- Кнопки диалога — 96×32 (пропорция 3:1, как на главной форме); `btnOk` —
  `Default`, `StyleClass = 'primary'` (синяя); `btnCancel` — обычная серая,
  `Cancel`.
- `Enter` → `btnOk.Default`, `Esc` → `btnCancel.Cancel`.
- Поле «Портфель» обязательно (`spec/UI-FORMS.md`): по умолчанию — текущий
  фильтр главного экрана, при «Все» — «Основной».
- При открытии фокус — на первом осмысленном поле (дата).

## Поведение

- Открытие: двойной клик по строке операции, `Enter` или `actEdit` уже вызывают
  `actEdit.Execute`; в `actEditExecute` — проверка `FGrid.FocusedRow.Sub >= 0`
  и показ `TFormTxEdit` модально.
- Предзаполнение контролов — значениями выбранной операции.
- Валидация — по `Ok`, не на каждое нажатие: числовые форматы количества, цены,
  комиссии, курса; все ошибки сразу в `pnlError`, фокус — на первое невалидное
  поле, `ModalResult := mrNone`.
- При `mrOk` — запись введённых значений в операцию (в спайке — в мок-строку),
  пересчёт итогов/статуса, обновление грида.

## Шаги

1. Добавить `src/ui/uitxedit.pas` + `src/ui/uitxedit.lfm` (архетип «диалог»).
2. Реализовать `EditTransaction(AOwner; var AOp: TOpRow; …): Boolean`:
   предзаполнение, валидация, возврат данных.
3. Подключить юнит в `mycoins.lpi` и `src/ui/uimain.pas`, обработчик `actEditExecute`.
4. Собрать `C:\lazarus\lazbuild.exe mycoins.lpi`, запустить с
   `--monitor-at=$(~\.config\opencode\tools\agent-point.ps1)`, проверить вид
   контрола даты (календарь), `TTyComboBox`, `TTyEdit`, кнопки.

## Открытые вопросы

- Набор полей спайка: Дата, Тип, Монета, Портфель, Кол-во, Цена,
  Валюта + Курс, Комиссия, Заметка — достаточно?
- Время (HH:MM) не вводим: в модели только дата.
