unit UILotList;

{$mode objfpc}{$H+}{$codepage utf8}

{ Список партий для списания в диалоге продажи. VST внутри панели: колонки
  «Партия», «Остаток», «К списанию». Порядок меняется перетаскиванием строк,
  «К списанию» редактируется двойным кликом или F2. Визуально повторяет
  основную таблицу: общие токены, метрики и отрисовка из UIGridStyle/UIPalette. }

interface

uses
  Classes, SysUtils, Controls, Graphics, Forms, StdCtrls, ExtCtrls, LCLType, Math, LazUTF8,
  {$ifdef Windows} ActiveX, {$else} laz.FakeActiveX, {$endif}
  laz.VirtualTrees, UIPalette, UIGridStyle, UINumFmt, CoreTypes;

type
  TLotRow = record
    PurchaseID: Int64;
    OccurredOn: string;
    Note: string;
    AvailableQty: Int64;   // остаток без учёта текущей продажи
    DeductQty: Int64;      // к списанию (редактируемое)
  end;
  TLotRows = array of TLotRow;

  TLotListEditor = class(TCustomPanel)
  private
    FTree: TLazVirtualStringTree;
    FRows: TLotRows;
    FOnChanged: TNotifyEvent;
    function Px(AValue: Integer): Integer;
    function RowText(ANode: PVirtualNode; AColumn: TColumnIndex): string;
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
    procedure TreeNewText(Sender: TBaseVirtualTree; Node: PVirtualNode;
      Column: TColumnIndex; const NewText: String);
    procedure TreeDragOver(Sender: TBaseVirtualTree; Source: TObject;
      Shift: TShiftState; State: TDragState; const Pt: TPoint; Mode: TDropMode;
      var Effect: LongWord; var Accept: Boolean);
    procedure TreeDragDrop(Sender: TBaseVirtualTree; Source: TObject;
      DataObject: IDataObject; Formats: TFormatArray; Shift: TShiftState;
      const Pt: TPoint; var Effect: LongWord; Mode: TDropMode);
    procedure TreeDblClick(Sender: TObject);
    procedure TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure LoadRows;
  public
    constructor Create(AOwner: TComponent); override;

    { Загрузить партии. APicks — существующие списания (для правки продажи):
      они идут первыми в своём порядке, остальные партии — после (FIFO). }
    procedure Load(const ALots: TLotOptions; const APicks: TLotPicks);
    { FIFO-инициализация: разложить ASaleQty по партиям по порядку строк. }
    procedure InitFifo(ASaleQty: Int64);
    function Picks: TLotPicks;
    function TotalDeduct: Int64;
    function Count: Integer;

    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
  end;

implementation

const
  ColLot = 0;
  ColRemain = 1;
  ColDeduct = 2;

{ TLotListEditor }

constructor TLotListEditor.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  BorderWidth := 1;
  ParentBackground := False;
  Color := clGridLine;

  FTree := TLazVirtualStringTree.Create(Self);
  FTree.Parent := Self;
  FTree.Align := alClient;
  FTree.BorderStyle := bsNone;
  FTree.Color := clGridCard;
  FTree.NodeDataSize := 0;
  FTree.TreeOptions.AutoOptions := [];
  FTree.TreeOptions.AnimationOptions := [];
  FTree.TreeOptions.MiscOptions := [toEditable, toFullRepaintOnResize];
  FTree.TreeOptions.PaintOptions := [toHideFocusRect, toShowRoot];
  FTree.TreeOptions.SelectionOptions := [toFullRowSelect];
  FTree.ScrollBarOptions.ScrollBars := ssAutoVertical;
  FTree.DefaultNodeHeight := Px(GridRowHeight);
  FTree.Indent := 0;
  FTree.Margin := Px(GridIndent);
  FTree.TextMargin := 0;
  FTree.DragMode := dmAutomatic;
  FTree.EditDelay := 0;
  FTree.Header.Height := Px(GridHeaderHeight);
  FTree.Header.Options := [hoVisible, hoColumnResize, hoOwnerDraw, hoHotTrack,
    hoAutoResize, hoAutoSpring];
  FTree.Header.Background := clGridCard;
  FTree.Colors.FocusedSelectionColor := clGridSelected;
  FTree.Colors.FocusedSelectionBorderColor := clGridSelected;
  FTree.Colors.UnfocusedSelectionColor := clGridSelected;
  FTree.Colors.UnfocusedSelectionBorderColor := clGridSelected;
  FTree.Colors.SelectionTextColor := clGridText;
  FTree.Colors.UnfocusedColor := clGridText;

  with FTree.Header.Columns.Add do
  begin
    Text := 'Партия';
    Width := Px(180);
    MinWidth := Px(GridMinColWidth);
    Options := [coAllowClick, coEnabled, coResizable, coVisible, coAutoSpring];
  end;
  with FTree.Header.Columns.Add do
  begin
    Text := 'Остаток';
    Width := Px(120);
    MinWidth := Px(GridMinColWidth);
    Alignment := taRightJustify;
    Options := [coAllowClick, coEnabled, coResizable, coVisible];
  end;
  with FTree.Header.Columns.Add do
  begin
    Text := 'К списанию';
    Width := Px(140);
    MinWidth := Px(GridMinColWidth);
    Alignment := taRightJustify;
    Options := [coAllowClick, coEnabled, coResizable, coVisible, coEditable];
  end;
  FTree.Header.MainColumn := 0;
  FTree.Header.AutoSizeIndex := 0;

  FTree.OnGetText := @TreeGetText;
  FTree.OnPaintText := @TreePaintText;
  FTree.OnDrawText := @TreeDrawText;
  FTree.OnMeasureTextWidth := @TreeMeasureText;
  FTree.OnBeforeItemErase := @TreeBeforeItemErase;
  FTree.OnBeforeCellPaint := @TreeBeforeCellPaint;
  FTree.OnAfterItemPaint := @TreeAfterItemPaint;
  FTree.OnHotChange := @TreeHotChange;
  FTree.OnHeaderDrawQueryElements := @TreeHeaderQuery;
  FTree.OnAdvancedHeaderDraw := @TreeHeaderDraw;
  FTree.OnNewText := @TreeNewText;
  FTree.OnDragOver := @TreeDragOver;
  FTree.OnDragDrop := @TreeDragDrop;
  FTree.OnDblClick := @TreeDblClick;
  FTree.OnKeyDown := @TreeKeyDown;
end;

function TLotListEditor.Px(AValue: Integer): Integer;
begin
  Result := GridPx(AValue);
end;

procedure TLotListEditor.LoadRows;
begin
  FTree.BeginUpdate;
  try
    FTree.Clear;
    FTree.RootNodeCount := Length(FRows);
  finally
    FTree.EndUpdate;
  end;
end;

function TLotListEditor.RowText(ANode: PVirtualNode;
  AColumn: TColumnIndex): string;
var
  R: TLotRow;
begin
  Result := '';
  if (ANode = nil) or (Integer(ANode^.Index) > High(FRows)) then
    Exit;
  R := FRows[ANode^.Index];
  case AColumn of
    ColLot:
      if R.Note = '' then
        Result := R.OccurredOn
      else
        Result := R.OccurredOn + '  ' + R.Note;
    ColRemain: Result := FmtQty(R.AvailableQty - R.DeductQty);
    ColDeduct: Result := FmtQty(R.DeductQty);
  end;
end;

procedure TLotListEditor.Load(const ALots: TLotOptions; const APicks: TLotPicks);
var
  I, J: Integer;
  Row: TLotRow;
  Used: array of Boolean;
begin
  FRows := nil;
  SetLength(Used, Length(ALots));

  { Сначала существующие списания — в их порядке. }
  for I := 0 to High(APicks) do
    for J := 0 to High(ALots) do
      if (ALots[J].PurchaseID = APicks[I].PurchaseID) and not Used[J] then
      begin
        Used[J] := True;
        Row.PurchaseID := ALots[J].PurchaseID;
        Row.OccurredOn := ALots[J].OccurredOn;
        Row.Note := ALots[J].Note;
        Row.AvailableQty := ALots[J].AvailableQty;
        Row.DeductQty := APicks[I].Qty;
        SetLength(FRows, Length(FRows) + 1);
        FRows[High(FRows)] := Row;
        Break;
      end;

  { Остальные партии — как пришли (уже FIFO от CoreApp). }
  for J := 0 to High(ALots) do
    if not Used[J] then
    begin
      Row.PurchaseID := ALots[J].PurchaseID;
      Row.OccurredOn := ALots[J].OccurredOn;
      Row.Note := ALots[J].Note;
      Row.AvailableQty := ALots[J].AvailableQty;
      Row.DeductQty := 0;
      SetLength(FRows, Length(FRows) + 1);
      FRows[High(FRows)] := Row;
    end;

  LoadRows;
end;

procedure TLotListEditor.InitFifo(ASaleQty: Int64);
var
  I: Integer;
  Rest: Int64;
begin
  Rest := ASaleQty;
  for I := 0 to High(FRows) do
  begin
    if Rest <= 0 then
      FRows[I].DeductQty := 0
    else if Rest >= FRows[I].AvailableQty then
    begin
      FRows[I].DeductQty := FRows[I].AvailableQty;
      Dec(Rest, FRows[I].AvailableQty);
    end
    else
    begin
      FRows[I].DeductQty := Rest;
      Rest := 0;
    end;
  end;
  FTree.Invalidate;
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

function TLotListEditor.Picks: TLotPicks;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to High(FRows) do
    if FRows[I].DeductQty > 0 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].PurchaseID := FRows[I].PurchaseID;
      Result[High(Result)].Qty := FRows[I].DeductQty;
    end;
end;

function TLotListEditor.TotalDeduct: Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FRows) do
    Inc(Result, FRows[I].DeductQty);
end;

function TLotListEditor.Count: Integer;
begin
  Result := Length(FRows);
end;

procedure TLotListEditor.TreeGetText(Sender: TBaseVirtualTree; Node: PVirtualNode;
  Column: TColumnIndex; TextType: TVSTTextType; var CellText: String);
begin
  CellText := Self.RowText(Node, Column);
end;

procedure TLotListEditor.TreePaintText(Sender: TBaseVirtualTree;
  const TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  TextType: TVSTTextType);
var
  R: TLotRow;
begin
  if (Node = nil) or (Integer(Node^.Index) > High(FRows)) then
    Exit;
  R := FRows[Node^.Index];
  if ((Column = ColDeduct) and (R.DeductQty = 0)) or (Column = ColRemain) then
    TargetCanvas.Font.Color := clGridMuted
  else
    TargetCanvas.Font.Color := clGridText;
end;

procedure TLotListEditor.TreeDrawText(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  const AText: String; const CellRect: TRect; var DefaultDraw: Boolean);
var
  S: string;
  X: Integer;
begin
  DefaultDraw := False;
  S := RowText(Node, Column);
  S := GridFitText(TargetCanvas, S, CellRect.Right - CellRect.Left);
  if (Column >= 0) and (FTree.Header.Columns[Column].Alignment = taRightJustify) then
    X := CellRect.Right - TargetCanvas.TextWidth(S)
  else
    X := CellRect.Left;
  TargetCanvas.Brush.Style := bsClear;
  TargetCanvas.TextOut(X,
    (CellRect.Top + CellRect.Bottom - TargetCanvas.TextHeight(S)) div 2, S);
end;

procedure TLotListEditor.TreeMeasureText(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  const AText: String; var Extent: Integer);
var
  S: string;
begin
  S := RowText(Node, Column);
  Extent := TargetCanvas.TextWidth(S);
  if (Column >= 0) and (FTree.Header.Columns[Column].Alignment = taRightJustify) then
    Inc(Extent, Px(GridIndent));
end;

procedure TLotListEditor.TreeBeforeItemErase(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; const ItemRect: TRect;
  var ItemColor: TColor; var EraseAction: TItemEraseAction);
begin
  if Node = FTree.HotNode then
    ItemColor := clGridHover
  else
    ItemColor := clGridCard;
  EraseAction := eaColor;
end;

procedure TLotListEditor.TreeBeforeCellPaint(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; Column: TColumnIndex;
  CellPaintMode: TVTCellPaintMode; CellRect: TRect; var ContentRect: TRect);
begin
  if (Column >= 0) and (FTree.Header.Columns[Column].Alignment = taRightJustify) then
    Dec(ContentRect.Right, Px(GridIndent));
end;

procedure TLotListEditor.TreeAfterItemPaint(Sender: TBaseVirtualTree;
  TargetCanvas: TCanvas; Node: PVirtualNode; const ItemRect: TRect);
begin
  TargetCanvas.Brush.Style := bsSolid;
  TargetCanvas.Brush.Color := clGridLine;
  TargetCanvas.FillRect(Rect(ItemRect.Left, ItemRect.Bottom - 1, ItemRect.Right,
    ItemRect.Bottom));
end;

procedure TLotListEditor.TreeHotChange(Sender: TBaseVirtualTree; OldNode,
  NewNode: PVirtualNode);
begin
  if OldNode <> nil then
    FTree.InvalidateNode(OldNode);
  if NewNode <> nil then
    FTree.InvalidateNode(NewNode);
end;

procedure TLotListEditor.TreeHeaderQuery(Sender: TVTHeader;
  var PaintInfo: THeaderPaintInfo; var Elements: THeaderPaintElements);
begin
  Elements := [hpeBackground, hpeText];
end;

procedure TLotListEditor.TreeHeaderDraw(Sender: TVTHeader;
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
  // Перед проходом текста VST сужает прямоугольник на 2 с каждой стороны.
  Dec(R.Left, 2);
  Dec(R.Top, 2);
  Inc(R.Right, 2);
  Inc(R.Bottom, 2);
  C.Font := FTree.Font;
  if PaintInfo.IsHoverIndex then
    C.Font.Color := clGridText
  else
    C.Font.Color := clGridMuted;
  C.Brush.Style := bsClear;
  CenterY := (R.Top + R.Bottom) div 2;
  if Col.Alignment = taRightJustify then
  begin
    TextRight := R.Right - Px(GridIndent);
    Title := GridFitText(C, Col.Text, TextRight - R.Left);
    X := TextRight - C.TextWidth(Title);
  end
  else
  begin
    X := R.Left + Px(GridIndent);
    Title := GridFitText(C, Col.Text, R.Right - X);
  end;
  C.TextOut(X, CenterY - C.TextHeight(Title) div 2, Title);
end;

procedure TLotListEditor.TreeNewText(Sender: TBaseVirtualTree; Node: PVirtualNode;
  Column: TColumnIndex; const NewText: String);
var
  V: Int64;
begin
  if (Column <> ColDeduct) or (Node = nil)
    or (Integer(Node^.Index) > High(FRows)) then
    Exit;
  if ParseScaled(NewText, 8, V) and (V >= 0)
    and (V <= FRows[Node^.Index].AvailableQty) then
    FRows[Node^.Index].DeductQty := V;
  FTree.InvalidateNode(Node);
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure TLotListEditor.TreeDragOver(Sender: TBaseVirtualTree; Source: TObject;
  Shift: TShiftState; State: TDragState; const Pt: TPoint; Mode: TDropMode;
  var Effect: LongWord; var Accept: Boolean);
begin
  Accept := Mode in [dmAbove, dmBelow];
  if Accept then
    Effect := 1; // DROPEFFECT_MOVE
end;

procedure TLotListEditor.TreeDragDrop(Sender: TBaseVirtualTree; Source: TObject;
  DataObject: IDataObject; Formats: TFormatArray; Shift: TShiftState;
  const Pt: TPoint; var Effect: LongWord; Mode: TDropMode);
var
  Src, Dst: PVirtualNode;
  SrcIdx, DstIdx, I: Integer;
  Row: TLotRow;
begin
  Src := FTree.GetFirstSelected;
  Dst := FTree.DropTargetNode;
  if (Src = nil) or (Dst = nil) or (Src = Dst) then
    Exit;
  SrcIdx := Src^.Index;
  DstIdx := Dst^.Index;
  if Mode = dmBelow then
    Inc(DstIdx);
  if (SrcIdx < 0) or (SrcIdx > High(FRows)) or (DstIdx < 0) then
    Exit;
  if SrcIdx = DstIdx then
    Exit;

  Row := FRows[SrcIdx];
  if SrcIdx < DstIdx then
  begin
    for I := SrcIdx to DstIdx - 2 do
      FRows[I] := FRows[I + 1];
    FRows[DstIdx - 1] := Row;
  end
  else
  begin
    for I := SrcIdx downto DstIdx + 1 do
      FRows[I] := FRows[I - 1];
    FRows[DstIdx] := Row;
  end;
  LoadRows;
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure TLotListEditor.TreeDblClick(Sender: TObject);
var
  Node: PVirtualNode;
begin
  Node := FTree.FocusedNode;
  if Node <> nil then
    FTree.EditNode(Node, ColDeduct);
end;

procedure TLotListEditor.TreeKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
var
  Node: PVirtualNode;
begin
  if Key = VK_F2 then
  begin
    Node := FTree.FocusedNode;
    if Node <> nil then
    begin
      FTree.EditNode(Node, ColDeduct);
      Key := 0;
    end;
  end;
end;

end.
