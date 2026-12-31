unit CoreTypes;

{$mode objfpc}{$H+}{$codepage utf8}

{ Типы и масштабы модели (spec/2-model.md). Без LCL: юнит подключается и из
  консольных тестов, и из форм. }

interface

uses
  SysUtils, DateUtils;

const
  { Масштабы хранения (spec/2-model.md, раздел «Точность значений»). }
  ScaleQty   = 100000000;  // 1e8: количество и цена
  ScalePrice = 100000000;  // 1e8
  ScaleRate  = 100000000;  // 1e8: 1 cur_id = rate base_cur_id
  ScaleFee   = 10000;      // 1e4: сумма, комиссия, итог сделки
  OneRate    = 100000000;  // rate при cur_id = base_cur_id

  { Настройки (таблица setting). }
  SettingVsCurrency       = 'vs_currency';
  SettingCalcCur          = 'calc_cur_id';
  SettingPortfolioID      = 'portfolio_id';
  SettingSmallBalance     = 'small_balance_threshold';
  SettingHideSmallBalances = 'hide_small_balances';

  DefaultVsCurrency        = 'usd';
  DefaultBaseCur           = 'usd';
  DefaultCalcCur           = 'usd';
  DefaultPortfolioName     = 'Основной';
  DefaultSmallBalance      = 0.1;
  DefaultHideSmallBalances = '0';

  { Допустимые валюты расчёта (spec/2-model.md §2.7). }
  CalcCurrencies: array [0..1] of string = ('usd', 'byn');

function UtcNowIso: string;

  { Произвольные операции: падение на нарушение инвариантов модели. }
type
  EAppError = class(Exception);

type
  TOpKind = (okBuy, okSell);

  TPortfolio = record
    ID: Int64;
    Name: string;
    Note: string;
  end;
  TPortfolios = array of TPortfolio;

  TCoinRef = record
    ID: string;       // coin_id (CoinGecko)
    Symbol: string;
    Name: string;
    IconURL: string;
    MarketCap: Int64; // USD целиком; в базе не хранится (spec/4-integrations.md §4.2.2)
  end;
  TCoinRefs = array of TCoinRef;

  TCurRef = record
    ID: string;       // cur_id (ISO-4217, нижний регистр)
    CurLabel: string;
  end;
  TCurRefs = array of TCurRef;

  { Покупка — партия. }
  TPurchase = record
    ID: Int64;
    PortfolioID: Int64;
    CoinID: string;
    OccurredOn: string;   // 'YYYY-MM-DD HH:MM'
    CurID: string;
    BaseCurID: string;
    Rate: Int64;
    Qty: Int64;
    Price: Int64;
    Fee: Int64;
    Note: string;
  end;
  TPurchases = array of TPurchase;

  TSale = record
    ID: Int64;
    PortfolioID: Int64;
    CoinID: string;
    OccurredOn: string;
    CurID: string;
    BaseCurID: string;
    Rate: Int64;
    Qty: Int64;
    Price: Int64;
    Fee: Int64;
    Note: string;
  end;
  TSales = array of TSale;

  TLotUsage = record
    SaleID: Int64;
    PurchaseID: Int64;
    Qty: Int64;
  end;
  TLotUsages = array of TLotUsage;

  TFxRate = record
    CurID: string;
    BaseCurID: string;
    Rate: Int64;
    FetchedAt: string;
  end;

  TQuote = record
    CoinID: string;
    CurID: string;
    Price: Int64;
    FetchedAt: string;
  end;
  TQuotes = array of TQuote;
  TQuoteCoinIDs = array of string;

  { Операция для показа в гриде (покупка-партия или продажа). }
  TOpRow = record
    Kind: TOpKind;
    ID: Int64;             // purchase_id / sale_id
    OccurredOn: string;
    CoinID: string;
    PortfolioID: Int64;
    PortfolioName: string;
    CurID: string;
    BaseCurID: string;
    Note: string;
    Qty: Int64;
    Price: Int64;
    Fee: Int64;
    Rate: Int64;
    Amount: Double;        // qty*price*rate, в базовой валюте, без комиссии
    PnL: Double;           // только для продажи, в базовой валюте
  end;
  TOpRows = array of TOpRow;

  { Позиция (актив) для показа в гриде. }
  TPositionRow = record
    CoinID: string;
    Symbol: string;
    Name: string;
    IconURL: string;
    Qty: Int64;            // остаток
    Cost: Double;          // себестоимость остатка, в базовой валюте
    AvgPrice: Double;      // средняя цена = Cost / Qty, в базовой валюте
    HasQuote: Boolean;
    Quote: Double;         // текущая котировка, в базовой валюте
    Value: Double;         // стоимость = Qty * Quote
    PnL: Double;           // Value - Cost
    Ops: TOpRows;
  end;
  TPositionRows = array of TPositionRow;

  { Партия, доступная для списания в диалоге продажи. }
  TLotOption = record
    PurchaseID: Int64;
    OccurredOn: string;
    Note: string;
    TotalQty: Int64;       // полное количество партии
    AvailableQty: Int64;   // остаток без учёта редактируемой продажи
  end;
  TLotOptions = array of TLotOption;

  { Списанное с партии количество (ввод диалога продажи). }
  TLotPick = record
    PurchaseID: Int64;
    Qty: Int64;
  end;
  TLotPicks = array of TLotPick;

implementation

function UtcNowIso: string;
begin
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss"Z"',
    LocalTimeToUniversal(Now));
end;

end.
