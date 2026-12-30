unit UIDialogs;

{$mode objfpc}{$H+}{$codepage utf8}

{ Общие тематические диалоги приложения: подтверждение перезаписи файла и
  сообщение об ошибке запуска. Только встроенные тематические диалоги. }

interface

uses
  Classes, SysUtils, Controls, Forms, Dialogs, LCLType,
  tyControls.Button, tyControls.Dialogs;

function ConfirmOverwriteFile(const APath: string): Boolean;
procedure ShowStartupError(const AMsg: string);

implementation

resourcestring
  rsOverwriteTitle = 'Подтверждение';
  rsOverwriteMsg = 'Файл уже существует:%s%s%sПерезаписать?';
  rsYes = '&Да';
  rsNo = '&Нет';
  rsStartupErrorTitle = 'Ошибка запуска';
  rsOk = '&ОК';

function ConfirmOverwriteFile(const APath: string): Boolean;
var
  Dlg: TTyDialog;
  Btn: TTyButton;
  BtnYes, BtnNo: TTyButton;
  I: Integer;
begin
  Dlg := TyBuildMessageDialog(
    Format(rsOverwriteMsg, [LineEnding, APath, LineEnding]),
    mtConfirmation, [mbYes, mbNo], rsOverwriteTitle);
  try
    BtnYes := nil;
    BtnNo := nil;
    for I := 0 to TyDialogButtonCount(Dlg) - 1 do
    begin
      Btn := TyDialogButton(Dlg, I);
      if Btn.ModalResult = mrYes then
      begin
        Btn.Caption := rsYes;
        BtnYes := Btn;
      end
      else if Btn.ModalResult = mrNo then
      begin
        Btn.Caption := rsNo;
        BtnNo := Btn;
      end;
    end;
    if BtnYes <> nil then
    begin
      BtnYes.Default := False;
      BtnYes.Cancel := False;
      BtnYes.StyleClass := '';
    end;
    if BtnNo <> nil then
    begin
      BtnNo.Default := True;
      BtnNo.Cancel := True;
      BtnNo.StyleClass := 'primary';
    end;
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
