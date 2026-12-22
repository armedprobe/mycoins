unit UIPalette;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  Graphics;

{ Семантические цвета данных и палитра таблиц: одна светлая тема для обеих ОС,
  без привязки к системной яркости (spec/5-ui.md). }

const
  { Палитра таблиц. TColor — $00BBGGRR, поэтому литералы записаны в обратном
    порядке байт. Общая для основной таблицы и редактора партий. }
  clGridWindow       = $00F7F5F4;  // #F4F5F7 фон окна
  clGridCard         = $00FFFFFF;  // #FFFFFF карточка, шапка, строки
  clGridLine         = $00E7E4E4;  // #E4E4E7 линии, рамка, точки-меню покоя
  clGridText         = $001B1818;  // #18181B основной текст
  clGridMuted        = $007A7171;  // #71717A шапка, отсутствующие значения
  clGridHover        = $00FBFAFA;  // #FAFAFB строка под курсором
  clGridGroup        = $00FBFAFA;  // #FAFAFB фон строки позиции
  clGridSelected     = $00FFF1E8;  // #E8F1FF выделенная строка
  clGridPnlUpBg      = $00E7FCDC;  // #DCFCE7 фон положительного P&L
  clGridPnlUpFg      = $003D8015;  // #15803D текст положительного P&L
  clGridPnlDownBg    = $00E2E2FE;  // #FEE2E2 фон отрицательного P&L
  clGridPnlDownFg    = $001C1CB9;  // #B91C1C текст отрицательного P&L
  clGridAccent       = $00EB6325;  // #2563EB акцент: рамка поля в фокусе

  { Семантические цвета данных, фиксированные токены светлой темы. }
  clDataPositive     = $003D8015;  // #15803D
  clDataNegative     = $001C1CB9;  // #B91C1C
  clDataWarning      = $000959B4;  // #B45909
  clDataMuted        = $007A7171;  // #71717A

implementation

end.
