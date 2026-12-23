unit UICsvImportForm;

{$mode objfpc}{$H+}{$codepage utf8}

{ Диалог импорта CSV (spec/6-ui-forms.md §6.7, раздел 5 ТЗ):
  портфель, путь к файлу, «Импортировать», «Отмена». Без портфеля импорт
  не запускается (R3). Отказ файла показывается в статусной строке. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls,
  tyControls.Button, tyControls.Edit, tyControls.ComboBox, tyControls.Panel,
  tyControls.TyLabel, tyControls.StatusBar, tyControls.Controller,
  tyControls.Types,
  CoreTypes, CoreApp, CoreCsvImport, UIPalette;

type
  TFormCsvImport = class(TForm)
    sbStatus: TTyStatusBar;
    pnlButtons: TTyPanel;
    btnImport: TTyButton;
    btnCancel: TTyButton;
    pnlBody: TTyPanel;
    rowPortfolio: TTyPanel;
    lblPortfolio: TTyLabel;
    cboPortfolio: TTyComboBox;
    rowFile: TTyPanel;
    lblFile: TTyLabel;
    edtFile: TTyEdit;
    {$warn 5024 off}
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure btnImportClick(Sender: TObject);
  private
    FApp: TCoreApp;
    FFilePath: string;
    FPortfolios: TPortfolios;
    FResult: TCsvImportResult;
    procedure SetData(AApp: TCoreApp; const AFilePath: string);
    function SelectedPortfolioID: Int64;
    procedure ShowStatus(const AMsg: string);
  public
    property Result: TCsvImportResult read FResult;
  end;

{ Возвращает True, если импорт завершён (успех или ошибка БД) и нужно
  показать информационное окно. Отказ файла/отмена — False. }
function RunCsvImportDialog(AOwner: TComponent; AApp: TCoreApp;
  const AFilePath: string; out AResult: TCsvImportResult): Boolean;

implementation

resourcestring
  rsSelectPortfolio = 'Выберите портфель для импорта';
  rsStatusPrefix = '%s: %s';

{$R *.lfm}

function RunCsvImportDialog(AOwner: TComponent; AApp: TCoreApp;
  const AFilePath: string; out AResult: TCsvImportResult): Boolean;
var
  Dlg: TFormCsvImport;
begin
  AResult := Default(TCsvImportResult);
  Dlg := TFormCsvImport.Create(AOwner);
  try
    Dlg.SetData(AApp, AFilePath);
    Result := Dlg.ShowModal = mrOk;
    if Result then
      AResult := Dlg.Result;
  finally
    Dlg.Free;
  end;
end;

procedure TFormCsvImport.FormCreate(Sender: TObject);
begin
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--surface', TyRGB(255, 255, 255)));
  sbStatus.Font.Color := clDataNegative;
  sbStatus.SimpleText := '';
  FResult := Default(TCsvImportResult);
end;

procedure TFormCsvImport.SetData(AApp: TCoreApp; const AFilePath: string);
var
  I, Sel, Preferred: Integer;
begin
  FApp := AApp;
  FFilePath := AFilePath;
  edtFile.Text := AFilePath;
  edtFile.SelStart := 0;
  FPortfolios := FApp.ListPortfolios;
  cboPortfolio.Items.Clear;
  for I := 0 to High(FPortfolios) do
    cboPortfolio.Items.Add(FPortfolios[I].Name);
  Sel := -1;
  Preferred := FApp.GetPortfolioID;
  if Preferred = 0 then
    Preferred := FApp.DefaultPortfolioID;
  for I := 0 to High(FPortfolios) do
    if FPortfolios[I].ID = Preferred then
    begin
      Sel := I;
      Break;
    end;
  if (Sel < 0) and (Length(FPortfolios) > 0) then
    Sel := 0;
  cboPortfolio.ItemIndex := Sel;
end;

procedure TFormCsvImport.FormShow(Sender: TObject);
begin
  ActiveControl := cboPortfolio;
end;

function TFormCsvImport.SelectedPortfolioID: Int64;
var
  I: Integer;
begin
  I := cboPortfolio.ItemIndex;
  if (I >= 0) and (I < Length(FPortfolios)) then
    Result := FPortfolios[I].ID
  else
    Result := 0;
end;

procedure TFormCsvImport.ShowStatus(const AMsg: string);
begin
  sbStatus.SimpleText := AMsg;
end;

procedure TFormCsvImport.btnImportClick(Sender: TObject);
var
  PortfolioID: Int64;
begin
  PortfolioID := SelectedPortfolioID;
  if PortfolioID = 0 then
  begin
    ShowStatus(rsSelectPortfolio);
    ModalResult := mrNone;
    Exit;
  end;
  FApp.ImportCsv(FFilePath, PortfolioID, FResult);
  if (FResult.Outcome = cioFileRefused) or
    (FResult.Outcome = cioNotStarted) then
  begin
    if FResult.RefusalCode <> '' then
      ShowStatus(Format(rsStatusPrefix, [FResult.RefusalCode, FResult.Message]))
    else
      ShowStatus(FResult.Message);
    ModalResult := mrNone;
    Exit;
  end;
  ModalResult := mrOk;
end;

initialization
  RegisterClasses([TTyButton, TTyEdit, TTyComboBox, TTyPanel, TTyLabel,
    TTyStatusBar]);
end.
