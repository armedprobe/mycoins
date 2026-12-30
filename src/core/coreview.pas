unit CoreView;

{$mode objfpc}{$H+}{$codepage utf8}

{ Состояние вида главного экрана: список активов или сделки открытой монеты.
  Без LCL: переходы и источник предзаполнения проверяются консольными тестами.
  Форма не хранит собственных правил переходов — вызывает модуль и применяет
  результат. }

interface

uses
  SysUtils, CoreTypes;

type
  TMainViewMode = (vmAssets, vmCoinDeals);

  TMainView = class
  private
    FMode: TMainViewMode;
    FCoinID: string;
  public
    constructor Create;

    { Перейти к сделкам монеты. Пустой coin_id игнорируется. }
    procedure OpenCoin(const ACoinID: string);
    { Вернуться к списку активов. Из списка ничего не меняет. }
    procedure BackToList;

    { Пересчитать вид после перечитывания данных. Если открытой монеты нет
      среди активов (включая скрытые малым остатком), вид возвращается к
      списку, а причина пишется в AReason. }
    procedure Reconcile(const AAssets: TPositionRows; out AReason: string);

    { Монета для предзаполнения формы: в списке — фокусная строка, в сделках —
      открытая монета, без фокуса — пусто. }
    function PrefillCoin(const AFocusedCoinID: string): string;

    property Mode: TMainViewMode read FMode;
    property CoinID: string read FCoinID;
  end;

implementation

resourcestring
  rsCoinMissing = 'Монета %s отсутствует в выбранном виде';

constructor TMainView.Create;
begin
  inherited Create;
  FMode := vmAssets;
  FCoinID := '';
end;

procedure TMainView.OpenCoin(const ACoinID: string);
begin
  if ACoinID = '' then
    Exit;
  FMode := vmCoinDeals;
  FCoinID := ACoinID;
end;

procedure TMainView.BackToList;
begin
  FMode := vmAssets;
  FCoinID := '';
end;

procedure TMainView.Reconcile(const AAssets: TPositionRows; out AReason: string);
var
  I: Integer;
begin
  AReason := '';
  if FMode <> vmCoinDeals then
    Exit;
  for I := 0 to High(AAssets) do
    if AAssets[I].CoinID = FCoinID then
      Exit;
  AReason := Format(rsCoinMissing, [FCoinID]);
  FMode := vmAssets;
  FCoinID := '';
end;

function TMainView.PrefillCoin(const AFocusedCoinID: string): string;
begin
  if FMode = vmCoinDeals then
    Result := FCoinID
  else
    Result := AFocusedCoinID;
end;

end.
