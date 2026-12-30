unit UIStartupForm;

{$mode objfpc}{$H+}{$codepage utf8}

{ Стартовый диалог выбора базы данных (spec/6-ui-forms.md §6.8,
  spec/3-user-story.md §3.11.1). Показывается, когда последняя база не найдена.
  Открытие существующей базы проверяет её и при отказе оставляет диалог
  открытым с причиной в статусной строке. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls, LCLType,
  tyControls.Button, tyControls.Panel, tyControls.TyLabel,
  tyControls.StatusBar, tyControls.Controller, tyControls.Types,
  CoreTypes, CoreApp, UIPalette, UIDialogs;

type
  TFormStartup = class(TForm)
    sbStatus: TTyStatusBar;
    pnlButtons: TTyPanel;
    btnOpenDb: TTyButton;
    btnNewDb: TTyButton;
    pnlBody: TTyPanel;
    rowMessage: TTyPanel;
    lblMessageLabel: TTyLabel;
    lblMessage: TTyLabel;
    {$warn 5024 off}
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure btnOpenDbClick(Sender: TObject);
    procedure btnNewDbClick(Sender: TObject);
  private
    FApp: TCoreApp;
    FDefaultDir: string;
    FChosenPath: string;
    procedure ShowError(const AMsg: string);
    procedure TryOpen(const APath: string);
    procedure TryCreate(const APath: string);
  public
    procedure SetData(AApp: TCoreApp; const ADefaultDir,
      AInitialError: string);
  end;

function RunStartupDialog(AOwner: TComponent; AApp: TCoreApp;
  const ADefaultDir, AInitialError: string; out APath: string): Boolean;

implementation

resourcestring
  rsOpenTitle = 'Открыть базу данных';
  rsNewTitle = 'Новая база данных';
  rsDbFilter = 'Базы данных mycoins (*.db)|*.db|Все файлы (*.*)|*.*';
  rsDefaultDbName = 'mycoins.db';

{$R *.lfm}

function RunStartupDialog(AOwner: TComponent; AApp: TCoreApp;
  const ADefaultDir, AInitialError: string; out APath: string): Boolean;
var
  Dlg: TFormStartup;
begin
  APath := '';
  Dlg := TFormStartup.Create(AOwner);
  try
    Dlg.SetData(AApp, ADefaultDir, AInitialError);
    Result := Dlg.ShowModal = mrOk;
    if Result then
      APath := Dlg.FChosenPath;
  finally
    Dlg.Free;
  end;
end;

procedure TFormStartup.FormCreate(Sender: TObject);
begin
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--surface', TyRGB(255, 255, 255)));
  sbStatus.Font.Color := clDataNegative;
  sbStatus.SimpleText := '';
  KeyPreview := True;
end;

procedure TFormStartup.FormShow(Sender: TObject);
begin
  ActiveControl := btnOpenDb;
end;

procedure TFormStartup.SetData(AApp: TCoreApp; const ADefaultDir,
  AInitialError: string);
begin
  FApp := AApp;
  FDefaultDir := ADefaultDir;
  if AInitialError <> '' then
    ShowError(AInitialError);
end;

procedure TFormStartup.ShowError(const AMsg: string);
begin
  sbStatus.SimpleText := AMsg;
end;

procedure TFormStartup.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) and (Shift = []) then
  begin
    ModalResult := mrCancel;
    Key := 0;
  end;
end;

procedure TFormStartup.TryOpen(const APath: string);
var
  Res: TFileOpResult;
begin
  Res := FApp.OpenExisting(APath);
  if Res.Outcome <> fooOk then
  begin
    ShowError(Res.Message);
    Exit;
  end;
  FChosenPath := FApp.CurrentPath;
  ModalResult := mrOk;
end;

procedure TFormStartup.TryCreate(const APath: string);
var
  Res: TFileOpResult;
begin
  Res := FApp.CreateNew(APath, False);
  if Res.Outcome = fooOverwriteNeeded then
  begin
    if not ConfirmOverwriteFile(APath) then
      Exit;
    Res := FApp.CreateNew(APath, True);
  end;
  if Res.Outcome <> fooOk then
  begin
    ShowError(Res.Message);
    Exit;
  end;
  FChosenPath := FApp.CurrentPath;
  ModalResult := mrOk;
end;

procedure TFormStartup.btnOpenDbClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  ShowError('');
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := rsOpenTitle;
    Dlg.Filter := rsDbFilter;
    Dlg.InitialDir := FDefaultDir;
    Dlg.Options := [ofFileMustExist, ofPathMustExist, ofHideReadOnly,
      ofEnableSizing];
    if not Dlg.Execute then
      Exit;
    TryOpen(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TFormStartup.btnNewDbClick(Sender: TObject);
var
  Dlg: TSaveDialog;
begin
  ShowError('');
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Title := rsNewTitle;
    Dlg.Filter := rsDbFilter;
    Dlg.InitialDir := FDefaultDir;
    Dlg.FileName := rsDefaultDbName;
    Dlg.DefaultExt := 'db';
    Dlg.Options := [ofPathMustExist, ofHideReadOnly, ofEnableSizing];
    if not Dlg.Execute then
      Exit;
    TryCreate(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

initialization
  RegisterClasses([TTyButton, TTyPanel, TTyLabel, TTyStatusBar]);
end.
