unit UICsvImportResult;

{$mode objfpc}{$H+}{$codepage utf8}

{ Информационное окно импорта CSV (spec/6-ui-forms.md §6.7, раздел 5 ТЗ):
  счётчики, путь к файлу ошибок и таблица «строка — код правила — текст»
  на TLazVirtualStringTree в оформлении основной таблицы.
  При ошибке БД вместо счётчиков выводится причина. }

interface

uses
  Classes, SysUtils, Types, Forms, Controls, Graphics, StdCtrls, ExtCtrls, Math,
  LazUTF8, LCLType, laz.VirtualTrees,
  tyControls.Button, tyControls.Edit, tyControls.Panel, tyControls.TyLabel,
  tyControls.Controller, tyControls.Types,
  CoreTypes, CoreCsvImport, UIPalette, UIGridStyle;

type
  TFormCsvImportResult = class(TForm)
    pnlButtons: TTyPanel;
    btnClose: TTyButton;
    pnlBody: TTyPanel;
    lblReason: TTyLabel;
    lblPurchases: TTyLabel;
    lblSales: TTyLabel;
    lblErrorCount: TTyLabel;
    rowFailed: TTyPanel;
    lblFailed: TTyLabel;
    edtFailedPath: TTyEdit;
    lblFailedError: TTyLabel;
    pnlErrors: TTyPanel;
    treeErrors: TLazVirtualStringTree;
    {$warn 5024 off}
    procedure FormCreate(Sender: TObject);
  private
    FIssues: TCsvImportIssues;
    function RowText(ANode: PVirtualNode; AColumn: TColumnIndex): string;
    procedure InitErrorsTable;
    procedure LayoutColumns;
    procedure TreeGetText(Sender: TBaseVirtualTree; Node: PVirtualNode;
      Column: TColumnIndex; TextType: TVSTTextType; var CellText: String);
    procedure TreePaintText(Sender: TBaseVirtualTree; const TargetCanvas: TCanvas;
      Node: PVirtualNode; Column: TColumnIndex; TextType: TVSTTextType);
    procedure TreeDrawText(Sender: TBaseVirtualTree; TargetCanvas: TCanvas;
      Node: PVirtualNode; Column: TColumnIndex; const AText: String;
      const CellRect: TRect; var DefaultDraw: Boolean);
    procedure TreeMeasureText(Sender: TBaseVirtualTree; TargetCanvas: TCanvas;
      Node: PVirtualNode; Column: TColumnIndex; const AText: String;
      var Extent: Integer);
    procedure TreeBeforeItemErase(Sender: TBaseVirtualTree; TargetCanvas: TCanvas;
      Node: PVirtualNode; const ItemRect: TRect; var ItemColor: TColor;
      var EraseAction: TItemEraseAction);
    procedure TreeBeforeCellPaint(Sender: TBaseVirtualTree; TargetCanvas: TCanvas;
      Node: PVirtualNode; Column: TColumnIndex; CellPaintMode: TVTCellPaintMode;
      CellRect: TRect; var ContentRect: TRect);
    procedure TreeAfterItemPaint(Sender: TBaseVirtualTree; TargetCanvas: TCanvas;
      Node: PVirtualNode; const ItemRect: TRect);
    procedure TreeHotChange(Sender: TBaseVirtualTree; OldNode, NewNode: PVirtualNode);
    procedure TreeHeaderQuery(Sender: TVTHeader; var PaintInfo: THeaderPaintInfo;
      var Elements: THeaderPaintElements);
    procedure TreeHeaderDraw(Sender: TVTHeader; var PaintInfo: THeaderPaintInfo;
      const Elements: THeaderPaintElements);
    procedure TreeResize(Sender: TObject);
  public
    procedure SetResult(const AResult: TCsvImportResult);
  end;

procedure ShowCsvImportResult(AOwner: TComponent; const AResult: TCsvImportResult);

implementation

const
  ColLine = 0;
  ColCode = 1;
  ColText = 2;

resourcestring
  rsPurchasesFmt = 'Покупок сохранено: %d';
  rsSalesFmt = 'Продаж сохранено: %d';
  rsErrorsFmt = 'Ошибочных строк: %d';
  rsFailedWriteFmt = 'Файл ошибок записать не удалось: %s';
  rsDbReasonFmt = 'Причина: %s';
  rsColLine = 'Строка';
  rsColCode = 'Код правила';
  rsColText = 'Текст';

{$R *.lfm}

procedure ShowCsvImportResult(AOwner: TComponent;
  const AResult: TCsvImportResult);
var
  Dlg: TFormCsvImportResult;
begin
  Dlg := TFormCsvImportResult.Create(AOwner);
  try
    Dlg.SetResult(AResult);
    Dlg.ShowModal;
  finally
    Dlg.Free;
  end;
end;

procedure TFormCsvImportResult.FormCreate(Sender: TObject);
begin
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--surface', TyRGB(255, 255, 255)));
  InitErrorsTable;
  LayoutColumns;
  ActiveControl := btnClose;
end;

procedure TFormCsvImportResult.InitErrorsTable;
var
  Col: TVirtualTreeColumn;
begin
  treeErrors.BorderStyle := bsNone;
  treeErrors.Color := clGridCard;
  treeErrors.NodeDataSize := 0;
  treeErrors.Font.Assign(Font);
  treeErrors.TreeOptions.AutoOptions := [];
  treeErrors.TreeOptions.AnimationOptions := [];
  treeErrors.TreeOptions.MiscOptions := [toFullRepaintOnResize];
  treeErrors.TreeOptions.PaintOptions := [toHideFocusRect, toShowRoot];
  treeErrors.TreeOptions.SelectionOptions := [toFullRowSelect];
  treeErrors.ScrollBarOptions.ScrollBars := ssAutoVertical;
  treeErrors.DefaultNodeHeight := GridPx(GridRowHeight);
  treeErrors.Indent := 0;
  treeErrors.Margin := GridPx(GridIndent);
  treeErrors.TextMargin := 0;
  treeErrors.Header.Height := GridPx(GridHeaderHeight);
  treeErrors.Header.Options := [hoVisible, hoColumnResize, hoOwnerDraw,
    hoHotTrack, hoAutoResize, hoAutoSpring];
  treeErrors.Header.Background := clGridCard;
  treeErrors.Colors.FocusedSelectionColor := clGridSelected;
  treeErrors.Colors.FocusedSelectionBorderColor := clGridSelected;
  treeErrors.Colors.UnfocusedSelectionColor := clGridSelected;
  treeErrors.Colors.UnfocusedSelectionBorderColor := clGridSelected;
  treeErrors.Colors.SelectionTextColor := clGridText;
  treeErrors.Colors.UnfocusedColor := clGridText;

  treeErrors.Header.Columns.Clear;
  Col := treeErrors.Header.Columns.Add;
  Col.Text := rsColLine;
  Col.Alignment := taRightJustify;
  Col.MinWidth := GridPx(GridMinColWidth);
  Col.Options := [coAllowClick, coEnabled, coResizable, coVisible, coAllowFocus];

  Col := treeErrors.Header.Columns.Add;
  Col.Text := rsColCode;
  Col.MinWidth := GridPx(GridMinColWidth);
  Col.Options := [coAllowClick, coEnabled, coResizable, coVisible, coAllowFocus];

  Col := treeErrors.Header.Columns.Add;
  Col.Text := rsColText;
  Col.MinWidth := GridPx(GridMinColWidth);
  Col.Options := [coAllowClick, coEnabled, coResizable, coVisible, coAllowFocus,
    coAutoSpring];

  treeErrors.Header.MainColumn := ColLine;
  treeErrors.Header.AutoSizeIndex := ColText;

  treeErrors.OnGetText := @TreeGetText;
  treeErrors.OnPaintText := @TreePaintText;
  treeErrors.OnDrawText := @TreeDrawText;
  treeErrors.OnMeasureTextWidth := @TreeMeasureText;
  treeErrors.OnBeforeItemErase := @TreeBeforeItemErase;
  treeErrors.OnBeforeCellPaint := @TreeBeforeCellPaint;
  treeErrors.OnAfterItemPaint := @TreeAfterItemPaint;
  treeErrors.OnHotChange := @TreeHotChange;
  treeErrors.OnHeaderDrawQueryElements := @TreeHeaderQuery;
  treeErrors.OnAdvancedHeaderDraw := @TreeHeaderDraw;
  treeErrors.OnResize := @TreeResize;
end;

procedure TFormCsvImportResult.LayoutColumns;
var
  Avail, MinW, WLine, WCode, WText: Integer;
begin
  if (treeErrors.Header.Columns.Count < 3) or (treeErrors.ClientWidth <= 0) then
    Exit;
  Avail := treeErrors.ClientWidth;
  MinW := GridPx(GridMinColWidth);
  WLine := Max(MinW, Avail * 12 div 100);
  WCode := Max(MinW, Avail * 18 div 100);
  if WLine + WCode + MinW > Avail then
  begin
    WLine := MinW;
    WCode := MinW;
  end;
  WText := Avail - WLine - WCode;
  if WText < MinW then
    WText := MinW;
  treeErrors.Header.Columns[ColLine].Width := WLine;
  treeErrors.Header.Columns[ColCode].Width := WCode;
  treeErrors.Header.Columns[ColText].Width := WText;
end;

procedure TFormCsvImportResult.TreeResize(Sender: TObject);
begin
  LayoutColumns;
end;

function TFormCsvImportResult.RowText(ANode: PVirtualNode;
  AColumn: TColumnIndex): string;
var
  Idx: Integer;
begin
  Result := '';
  if ANode = nil then
    Exit;
  Idx := ANode^.Index;
  if (Idx < 0) or (Idx > High(FIssues)) then
    Exit;
  case AColumn of
    ColLine: Result := IntToStr(FIssues[Idx].LineNo);
    ColCode: Result := FIssues[Idx].Code;
    ColText: Result := FIssues[Idx].Text;
  end;
end;

procedure TFormCsvImportResult.TreeGetText(Sender: TBaseVirtualTree;
  Node: PVirtualNode; Column: TColumnIndex; TextType: TVSTTextType;
  var CellText: String);
begin
  CellText := RowText(Node, Column);
end;

procedure TFormCsvImportResult.TreePaintText(Sender: TBaseVirtualTree;
  const TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  TextType: TVSTTextType);
begin
  TargetCanvas.Font := treeErrors.Font;
  if Column = ColLine then
    TargetCanvas.Font.Color := clGridMuted
  else
    TargetCanvas.Font.Color := clGridText;
end;

procedure TFormCsvImportResult.TreeDrawText(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  const AText: String; const CellRect: TRect; var DefaultDraw: Boolean);
var
  S: string;
  X: Integer;
begin
  DefaultDraw := False;
  S := RowText(Node, Column);
  S := GridFitText(TargetCanvas, S, CellRect.Right - CellRect.Left);
  if (Column >= 0) and
    (treeErrors.Header.Columns[Column].Alignment = taRightJustify) then
    X := CellRect.Right - TargetCanvas.TextWidth(S)
  else
    X := CellRect.Left;
  TargetCanvas.Brush.Style := bsClear;
  TargetCanvas.TextOut(X,
    (CellRect.Top + CellRect.Bottom - TargetCanvas.TextHeight(S)) div 2, S);
end;

procedure TFormCsvImportResult.TreeMeasureText(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  const AText: String; var Extent: Integer);
var
  S: string;
begin
  S := RowText(Node, Column);
  Extent := TargetCanvas.TextWidth(S);
  if (Column >= 0) and
    (treeErrors.Header.Columns[Column].Alignment = taRightJustify) then
    Inc(Extent, GridPx(GridIndent));
end;

procedure TFormCsvImportResult.TreeBeforeItemErase(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; const ItemRect: TRect;
  var ItemColor: TColor; var EraseAction: TItemEraseAction);
begin
  if Node = treeErrors.HotNode then
    ItemColor := clGridHover
  else
    ItemColor := clGridCard;
  EraseAction := eaColor;
end;

procedure TFormCsvImportResult.TreeBeforeCellPaint(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  CellPaintMode: TVTCellPaintMode; CellRect: TRect; var ContentRect: TRect);
begin
  if (Column >= 0) and
    (treeErrors.Header.Columns[Column].Alignment = taRightJustify) then
    Dec(ContentRect.Right, GridPx(GridIndent));
end;

procedure TFormCsvImportResult.TreeAfterItemPaint(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; const ItemRect: TRect);
begin
  TargetCanvas.Brush.Style := bsSolid;
  TargetCanvas.Brush.Color := clGridLine;
  TargetCanvas.FillRect(Rect(ItemRect.Left, ItemRect.Bottom - 1, ItemRect.Right,
    ItemRect.Bottom));
end;

procedure TFormCsvImportResult.TreeHotChange(Sender: TBaseVirtualTree;
  OldNode, NewNode: PVirtualNode);
begin
  if OldNode <> nil then
    treeErrors.InvalidateNode(OldNode);
  if NewNode <> nil then
    treeErrors.InvalidateNode(NewNode);
end;

procedure TFormCsvImportResult.TreeHeaderQuery(Sender: TVTHeader;
  var PaintInfo: THeaderPaintInfo; var Elements: THeaderPaintElements);
begin
  Elements := [hpeBackground, hpeText];
end;

procedure TFormCsvImportResult.TreeHeaderDraw(Sender: TVTHeader;
  var PaintInfo: THeaderPaintInfo; const Elements: THeaderPaintElements);
var
  C: TCanvas;
  R: TRect;
  Col: TVirtualTreeColumn;
  Title: string;
  CenterY, X, TextRight: Integer;
begin
  C := PaintInfo.TargetCanvas;
  R := PaintInfo.PaintRectangle;
  if hpeBackground in Elements then
  begin
    C.Brush.Style := bsSolid;
    C.Brush.Color := clGridCard;
    C.FillRect(R);
    C.Brush.Color := clGridLine;
    C.FillRect(Rect(R.Left, R.Bottom - 1, R.Right, R.Bottom));
  end;
  Col := PaintInfo.Column;
  if (Col = nil) or not (hpeText in Elements) then
    Exit;
  { VST сужает PaintRectangle на 2 px с каждой стороны перед проходом текста. }
  InflateRect(R, 2, 2);
  C.Font := treeErrors.Font;
  if PaintInfo.IsHoverIndex then
    C.Font.Color := clGridText
  else
    C.Font.Color := clGridMuted;
  C.Brush.Style := bsClear;
  CenterY := (R.Top + R.Bottom) div 2;
  if Col.Alignment = taRightJustify then
  begin
    TextRight := R.Right - GridPx(GridIndent);
    Title := GridFitText(C, Col.Text, TextRight - R.Left);
    X := TextRight - C.TextWidth(Title);
  end
  else
  begin
    X := R.Left + GridPx(GridIndent);
    Title := GridFitText(C, Col.Text, R.Right - X);
  end;
  C.TextOut(X, CenterY - C.TextHeight(Title) div 2, Title);
end;

procedure TFormCsvImportResult.SetResult(const AResult: TCsvImportResult);
begin
  if AResult.Outcome = cioDbError then
  begin
    lblReason.Visible := True;
    lblReason.Caption := Format(rsDbReasonFmt, [AResult.Message]);
    lblPurchases.Visible := False;
    lblSales.Visible := False;
    lblErrorCount.Visible := False;
    rowFailed.Visible := False;
    lblFailedError.Visible := False;
    pnlErrors.Visible := False;
    Exit;
  end;

  lblReason.Visible := False;
  lblPurchases.Visible := True;
  lblSales.Visible := True;
  lblErrorCount.Visible := True;
  pnlErrors.Visible := True;

  lblPurchases.Caption := Format(rsPurchasesFmt, [AResult.Purchases]);
  lblSales.Caption := Format(rsSalesFmt, [AResult.Sales]);
  lblErrorCount.Caption := Format(rsErrorsFmt, [Length(AResult.Issues)]);
  edtFailedPath.Text := AResult.FailedPath;
  edtFailedPath.SelStart := 0;
  if AResult.FailedWriteError <> '' then
  begin
    rowFailed.Visible := False;
    lblFailedError.Visible := True;
    lblFailedError.Caption := Format(rsFailedWriteFmt,
      [AResult.FailedWriteError]);
  end
  else
  begin
    rowFailed.Visible := True;
    lblFailedError.Visible := False;
  end;

  FIssues := Copy(AResult.Issues, 0, Length(AResult.Issues));
  treeErrors.BeginUpdate;
  try
    treeErrors.Clear;
    treeErrors.RootNodeCount := Length(FIssues);
  finally
    treeErrors.EndUpdate;
  end;
  treeErrors.Invalidate;
  LayoutColumns;
end;

initialization
  RegisterClasses([TTyButton, TTyEdit, TTyPanel, TTyLabel,
    TLazVirtualStringTree]);
end.
