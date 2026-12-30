unit TestDbFiles;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, Classes, db, sqldb, sqlite3conn,
  CoreTypes, CoreApp;

type
  TTestDbFiles = class(TTestCase)
  private
    FDir: string;
    FPathA: string;
    FPathB: string;
    FApp: TCoreApp;
    procedure DeleteDir;
    function MakePath(const AName: string): string;
    function ReadBytes(const APath: string): string;
    procedure WriteForeignSqlite(const APath: string);
    procedure AddBitcoin;
    procedure AddBuy;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestCreateNewDb;
    procedure TestOpenExistingMissingRefused;
    procedure TestOpenForeignRefusedKeepsCurrent;
    procedure TestOpenExistingMycoins;
    procedure TestSwitchReadsSettingsFromNewDb;
    procedure TestCopySnapshotWhileOpen;
    procedure TestMoveReconnectAndRemoveSource;
    procedure TestMoveFailureKeepsSourceOpen;
    procedure TestTargetSameAsOpenRejected;
    procedure TestCopyOverwriteFlow;
    procedure TestMoveAndCreateOverwriteFlow;
    procedure TestCreateOverwriteNonCurrentTarget;
  end;

implementation

procedure TTestDbFiles.SetUp;
begin
  FDir := GetTempDir + 'mycoins_dbfiles_' + IntToStr(Random(1000000000));
  ForceDirectories(FDir);
  FPathA := MakePath('a.db');
  FPathB := MakePath('b.db');
  FApp := TCoreApp.Create;
end;

procedure TTestDbFiles.TearDown;
begin
  FApp.Close;
  FApp.Free;
  DeleteDir;
end;

procedure TTestDbFiles.DeleteDir;
var
  SR: TSearchRec;
begin
  if FindFirst(FDir + PathDelim + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Name <> '.') and (SR.Name <> '..') then
        DeleteFile(FDir + PathDelim + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  RemoveDir(FDir);
end;

function TTestDbFiles.MakePath(const AName: string): string;
begin
  Result := FDir + PathDelim + AName;
end;

function TTestDbFiles.ReadBytes(const APath: string): string;
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, FS.Size);
    if FS.Size > 0 then
      FS.ReadBuffer(Result[1], FS.Size);
  finally
    FS.Free;
  end;
end;

procedure TTestDbFiles.WriteForeignSqlite(const APath: string);
var
  C: TSQLite3Connection;
  T: TSQLTransaction;
begin
  C := TSQLite3Connection.Create(nil);
  T := TSQLTransaction.Create(nil);
  try
    C.DatabaseName := APath;
    C.Transaction := T;
    T.DataBase := C;
    C.Open;
    T.StartTransaction;
    C.ExecuteDirect('CREATE TABLE other (id INTEGER)');
    T.Commit;
  finally
    T.Free;
    C.Free;
  end;
end;

procedure TTestDbFiles.AddBitcoin;
var
  Coins: TCoinRefs;
begin
  SetLength(Coins, 1);
  Coins[0].ID := 'bitcoin';
  Coins[0].Symbol := 'btc';
  Coins[0].Name := 'Bitcoin';
  Coins[0].IconURL := '';
  Coins[0].MarketCap := 1000000000000;
  FApp.ImportCoins(Coins);
end;

procedure TTestDbFiles.AddBuy;
var
  P: TPurchase;
  ID: Int64;
begin
  AddBitcoin;
  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'bitcoin';
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 100000000;
  FApp.SaveBuy(P, ID);
end;

procedure TTestDbFiles.TestCreateNewDb;
var
  Res: TFileOpResult;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('новая база создана', Ord(fooOk), Ord(Res.Outcome));
  AssertTrue('файл существует', FileExists(FPathA));
  AssertEquals('текущий путь — новая база', FPathA, FApp.CurrentPath);
  AssertTrue('портфель «Основной» создан', FApp.DefaultPortfolioID > 0);
  AssertTrue('справочник валют заполнен', Length(FApp.ListCurrencies) >= 2);
  AssertEquals('справочник монет пуст', 0, Length(FApp.ListCoins));
end;

procedure TTestDbFiles.TestOpenExistingMissingRefused;
var
  Res: TFileOpResult;
begin
  Res := FApp.OpenExisting(FPathA);
  AssertEquals('отсутствующий файл отклонён', Ord(fooError), Ord(Res.Outcome));
  AssertTrue('причина указывает путь', Pos(FPathA, Res.Message) > 0);
end;

procedure TTestDbFiles.TestOpenForeignRefusedKeepsCurrent;
var
  Foreign: string;
  Before, After: string;
  Res: TFileOpResult;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('исходная база открыта', Ord(fooOk), Ord(Res.Outcome));
  FApp.SetCalcCurrency('byn');
  Foreign := MakePath('foreign.db');
  WriteForeignSqlite(Foreign);
  Before := ReadBytes(Foreign);
  Res := FApp.OpenExisting(Foreign);
  AssertEquals('чужой файл отклонён', Ord(fooError), Ord(Res.Outcome));
  AssertTrue('причина указывает путь', Pos(Foreign, Res.Message) > 0);
  After := ReadBytes(Foreign);
  AssertEquals('чужой файл не изменён', Before, After);
  AssertEquals('текущая база осталась открытой', FPathA, FApp.CurrentPath);
  AssertEquals('настройки текущей базы не потеряны', 'byn',
    FApp.GetCalcCurrency);
end;

procedure TTestDbFiles.TestOpenExistingMycoins;
var
  Res: TFileOpResult;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база создана', Ord(fooOk), Ord(Res.Outcome));
  FApp.SetCalcCurrency('byn');
  FApp.Close;
  Res := FApp.OpenExisting(FPathA);
  AssertEquals('своя база открыта', Ord(fooOk), Ord(Res.Outcome));
  AssertEquals('путь открытой базы', FPathA, FApp.CurrentPath);
  AssertEquals('настройка прочитана', 'byn', FApp.GetCalcCurrency);
end;

procedure TTestDbFiles.TestSwitchReadsSettingsFromNewDb;
var
  Res: TFileOpResult;
  PortID: Int64;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база A создана', Ord(fooOk), Ord(Res.Outcome));
  PortID := FApp.DefaultPortfolioID;
  FApp.SetCalcCurrency('byn');
  FApp.SetHideSmallBalances(True);
  FApp.SetPortfolioID(PortID);

  Res := FApp.CreateNew(FPathB, False);
  AssertEquals('база B создана', Ord(fooOk), Ord(Res.Outcome));
  AssertEquals('валюта расчёта из B', 'usd', FApp.GetCalcCurrency);
  AssertFalse('малые остатки из B', FApp.GetHideSmallBalances);
  AssertEquals('портфель из B', 0, FApp.GetPortfolioID);

  Res := FApp.OpenExisting(FPathA);
  AssertEquals('база A открыта повторно', Ord(fooOk), Ord(Res.Outcome));
  AssertEquals('валюта расчёта из A', 'byn', FApp.GetCalcCurrency);
  AssertTrue('малые остатки из A', FApp.GetHideSmallBalances);
  AssertEquals('портфель из A', PortID, FApp.GetPortfolioID);
end;

procedure TTestDbFiles.TestCopySnapshotWhileOpen;
var
  Res: TFileOpResult;
  App2: TCoreApp;
  Rows: TPositionRows;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база создана', Ord(fooOk), Ord(Res.Outcome));
  AddBuy;
  Res := FApp.CopyDb(FPathB, False);
  AssertEquals('копия создана', Ord(fooOk), Ord(Res.Outcome));
  AssertTrue('файл копии существует', FileExists(FPathB));
  AssertEquals('текущая база не сменилась', FPathA, FApp.CurrentPath);

  Rows := FApp.GetPositions(0, DefaultBaseCur);
  AssertEquals('текущая база видит сделку', 1, Length(Rows));

  App2 := TCoreApp.Create;
  try
    Res := App2.OpenExisting(FPathB);
    AssertEquals('копия открывается как база mycoins', Ord(fooOk),
      Ord(Res.Outcome));
    Rows := App2.GetPositions(0, DefaultBaseCur);
    AssertEquals('копия содержит сохранённую сделку', 1, Length(Rows));
  finally
    App2.Free;
  end;
end;

procedure TTestDbFiles.TestMoveReconnectAndRemoveSource;
var
  Res: TFileOpResult;
  Rows: TPositionRows;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база создана', Ord(fooOk), Ord(Res.Outcome));
  AddBuy;
  FApp.SetCalcCurrency('byn');
  Res := FApp.MoveDb(FPathB, False);
  AssertEquals('перемещение выполнено', Ord(fooOk), Ord(Res.Outcome));
  AssertEquals('текущий путь — новый', FPathB, FApp.CurrentPath);
  AssertFalse('исходный файл удалён', FileExists(FPathA));
  AssertTrue('новый файл существует', FileExists(FPathB));
  AssertEquals('настройка сохранилась', 'byn', FApp.GetCalcCurrency);
  Rows := FApp.GetPositions(0, DefaultBaseCur);
  AssertEquals('сделка доступна после перемещения', 1, Length(Rows));
end;

procedure TTestDbFiles.TestMoveFailureKeepsSourceOpen;
var
  Res: TFileOpResult;
  Target: string;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база создана', Ord(fooOk), Ord(Res.Outcome));
  AddBuy;
  FApp.SetCalcCurrency('byn');
  Target := FDir + PathDelim + 'no_such_dir' + PathDelim + 'b.db';
  Res := FApp.MoveDb(Target, False);
  AssertEquals('перемещение не удалось', Ord(fooError), Ord(Res.Outcome));
  AssertTrue('причина указывает путь', Pos(Target, Res.Message) > 0);
  AssertEquals('остались на исходном пути', FPathA, FApp.CurrentPath);
  AssertTrue('исходный файл на месте', FileExists(FPathA));
  AssertEquals('исходная база снова открыта', 'byn', FApp.GetCalcCurrency);
  AssertEquals('данные доступны', 1, Length(FApp.GetPositions(0, DefaultBaseCur)));
end;

procedure TTestDbFiles.TestTargetSameAsOpenRejected;
var
  Res: TFileOpResult;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база создана', Ord(fooOk), Ord(Res.Outcome));
  AddBuy;

  Res := FApp.CopyDb(FPathA, True);
  AssertEquals('копия поверх открытой базы отклонена', Ord(fooError),
    Ord(Res.Outcome));
  AssertEquals('текущая база не изменилась', FPathA, FApp.CurrentPath);

  Res := FApp.MoveDb(FPathA, True);
  AssertEquals('перемещение на себя отклонено', Ord(fooError),
    Ord(Res.Outcome));
  AssertEquals('текущая база не изменилась', FPathA, FApp.CurrentPath);
  AssertTrue('файл на месте', FileExists(FPathA));

  Res := FApp.CreateNew(FPathA, True);
  AssertEquals('создание поверх открытой базы отклонено', Ord(fooError),
    Ord(Res.Outcome));
  AssertEquals('текущая база не изменилась', FPathA, FApp.CurrentPath);
  AssertEquals('данные не потеряны', 1, Length(FApp.GetPositions(0, DefaultBaseCur)));
end;

procedure TTestDbFiles.TestCopyOverwriteFlow;
var
  Res: TFileOpResult;
  Before, After: string;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база создана', Ord(fooOk), Ord(Res.Outcome));
  Res := FApp.CopyDb(FPathB, False);
  AssertEquals('первая копия создана', Ord(fooOk), Ord(Res.Outcome));
  Before := ReadBytes(FPathB);

  Res := FApp.CopyDb(FPathB, False);
  AssertEquals('существующая цель требует перезаписи', Ord(fooOverwriteNeeded),
    Ord(Res.Outcome));
  After := ReadBytes(FPathB);
  AssertEquals('без подтверждения цель не изменена', Before, After);

  Res := FApp.CopyDb(FPathB, True);
  AssertEquals('с подтверждением копия перезаписана', Ord(fooOk),
    Ord(Res.Outcome));
  AssertEquals('текущая база та же', FPathA, FApp.CurrentPath);
end;

procedure TTestDbFiles.TestMoveAndCreateOverwriteFlow;
var
  Res: TFileOpResult;
  Before, After: string;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('база создана', Ord(fooOk), Ord(Res.Outcome));
  Res := FApp.CopyDb(FPathB, False);
  AssertEquals('цель подготовлена', Ord(fooOk), Ord(Res.Outcome));
  Before := ReadBytes(FPathB);

  Res := FApp.MoveDb(FPathB, False);
  AssertEquals('перемещение в существующую цель требует перезаписи',
    Ord(fooOverwriteNeeded), Ord(Res.Outcome));
  AssertEquals('исходная база осталась открытой', FPathA, FApp.CurrentPath);
  AssertTrue('исходный файл на месте', FileExists(FPathA));
  After := ReadBytes(FPathB);
  AssertEquals('цель не изменена без подтверждения', Before, After);

  Res := FApp.CreateNew(FPathB, False);
  AssertEquals('создание в существующую цель требует перезаписи',
    Ord(fooOverwriteNeeded), Ord(Res.Outcome));
  After := ReadBytes(FPathB);
  AssertEquals('цель не изменена при отказе', Before, After);

  Res := FApp.MoveDb(FPathB, True);
  AssertEquals('перемещение с перезаписью выполнено', Ord(fooOk),
    Ord(Res.Outcome));
  AssertEquals('открыта база по новому пути', FPathB, FApp.CurrentPath);
  AssertFalse('исходный файл удалён', FileExists(FPathA));

  Res := FApp.CreateNew(FPathB, True);
  AssertEquals('создание поверх открытой цели отклонено', Ord(fooError),
    Ord(Res.Outcome));
end;

procedure TTestDbFiles.TestCreateOverwriteNonCurrentTarget;
var
  Res: TFileOpResult;
  Before, After: string;
begin
  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('цель создана', Ord(fooOk), Ord(Res.Outcome));
  Before := ReadBytes(FPathA);
  Res := FApp.CreateNew(FPathB, False);
  AssertEquals('переключились на вторую базу', Ord(fooOk), Ord(Res.Outcome));
  AssertEquals('вторая база открыта', FPathB, FApp.CurrentPath);

  Res := FApp.CreateNew(FPathA, False);
  AssertEquals('существующая неоткрытая цель требует перезаписи',
    Ord(fooOverwriteNeeded), Ord(Res.Outcome));
  After := ReadBytes(FPathA);
  AssertEquals('без подтверждения цель не изменена', Before, After);

  Res := FApp.CreateNew(FPathA, True);
  AssertEquals('подтверждённая перезапись создаёт новую базу', Ord(fooOk),
    Ord(Res.Outcome));
  AssertEquals('новая база открыта', FPathA, FApp.CurrentPath);
  AssertEquals('справочник монет новой базы пуст', 0,
    Length(FApp.ListCoins));
end;

initialization
  RegisterTest(TTestDbFiles);
end.
