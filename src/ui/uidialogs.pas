unit UIDialogs;

{$mode objfpc}{$H+}{$codepage utf8}

{ Общие тематические диалоги приложения: подтверждение перезаписи файла и
  сообщение об ошибке запуска. Только встроенные тематические диалоги. }

interface

uses
  Classes, SysUtils, Controls, Forms, Dialogs, LCLType,
  tyControls.Button, tyControls.TyLabel, tyControls.Dialogs;

function ConfirmOverwriteFile(const APath: string): Boolean;
procedure ShowStartupError(const AMsg: string);

implementation

resourcestring
  rsOverwriteTitle = 'Подтверждение';
  rsOverwriteMsg = 'Файл уже существует:%s%s%sПерезаписать?';
  rsYes = 'Да';
  rsNo = 'Нет';
  rsStartupErrorTitle = 'Ошибка запуска';
  rsOk = 'ОК';

function ConfirmOverwriteFile(const APath: string): Boolean;
var
  Dlg: TTyDialog;
  Lbl: TTyLabel;
  Btn: TTyButton;
  PPI, TextW, TextH, MeasuredW: Integer;
begin
  Dlg := TTyDialog.CreateNew(Application);
  try
    Dlg.Caption := rsOverwriteTitle;
    Lbl := TTyLabel.Create(Dlg);
    Lbl.Parent := Dlg;
    Lbl.Caption := Format(rsOverwriteMsg, [LineEnding, APath, LineEnding]);
    Lbl.WordWrap := True;
    PPI := Dlg.Font.PixelsPerInch;
    if PPI <= 0 then
      PPI := 96;
    Lbl.MeasureCaption(PPI, Dlg.Px(360), TextW, TextH);
    if TextW < Dlg.Px(260) then
      TextW := Dlg.Px(260);
    if TextW > Dlg.Px(360) then
      TextW := Dlg.Px(360);
    Lbl.MeasureCaption(PPI, TextW, MeasuredW, TextH);
    if TextH < 1 then
      TextH := 1;
    if TextH > Dlg.Px(240) then
      TextH := Dlg.Px(240);
    Lbl.SetBounds(Dlg.Px(16), Dlg.TitleHeight + Dlg.Px(12), TextW, TextH);
    Btn := Dlg.AddButton(rsNo, mrNo, True, True);
    Btn.StyleClass := 'primary';
    Dlg.AddButton(rsYes, mrYes, False, False);
    Dlg.AutoSizeToContent(Dlg.Px(16) + TextW + Dlg.Px(16), TextH);
    Result := Dlg.ShowModal = mrYes;
  finally
    Dlg.Free;
  end;
end;

procedure ShowStartupError(const AMsg: string);
var
  Dlg: TTyDialog;
  Btn: TTyButton;
  I: Integer;
begin
  Dlg := TyBuildMessageDialog(AMsg, mtError, [mbOK], rsStartupErrorTitle);
  try
    for I := 0 to TyDialogButtonCount(Dlg) - 1 do
    begin
      Btn := TyDialogButton(Dlg, I);
      if Btn.ModalResult = mrOK then
      begin
        Btn.Caption := rsOk;
        Btn.Default := True;
        Btn.Cancel := True;
      end;
    end;
    Dlg.ShowModal;
  finally
    Dlg.Free;
  end;
end;

end.
