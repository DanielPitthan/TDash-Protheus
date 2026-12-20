-- TDash: diagnostico do Fiscal - reforma tributaria (CBS, IBS e Imposto Seletivo, regras de 2027)
--
-- SOMENTE LEITURA: so SELECT, nada e criado nem alterado. Sem dado de pessoa (nota so pelo numero, cliente so
-- pelo codigo).
-- Objetivo: confirmar no ambiente as ligacoes que a centralizacao e a conferencia com a calculadora da Receita
-- usam (fis.ledger, fis.cbs_balance, fis.ibs_balance, fis.is_total, fis.rtc_check):
--   F2D (tributo calculado do item) -> F2E pela sigla (F2E_TRIB = F2D_TRIB) -> F2E_IDTRIB (ID TOTVS);
--   F2D -> CJ3 (escrituracao: CST, CCT, valor tributado) por CJ3_IDF2D = F2D_ID.
--
-- Antes de rodar:
--   1. troque o sufixo 010 (empresa 01) pelo da empresa usada no TDash;
--   2. ajuste a filial e o periodo abaixo (o mes mais recente com notas com CBS/IBS basta).
-- Escrito para SQL Server. Mande o resultado de cada consulta numerada.

DECLARE @FILIAL VARCHAR(10) = '1001';   -- a mesma filial do app
DECLARE @DE     VARCHAR(8)  = '20261101';
DECLARE @ATE    VARCHAR(8)  = '20261219';

-- R1) Cadastro dos tributos genericos: a classificacao usa os IDs TOTVS
--     000060 IBS UF | 000061 IBS municipio | 000062 CBS | 000063 IS
--     000064-000066 tributacao regular | 000067-000068 credito presumido | 000069-000070 monofasico
--     Esperado: uma linha para cada ID usado. Sigla com F2E_IDTRIB vazio cai na regra antiga (sigla CBS.../IBS...).
SELECT F2E_FILIAL, F2E_TRIB, RTRIM(F2E_DESC) AS DESCRICAO, F2E_IDTRIB, RTRIM(F2E_DIDTRB) AS DESCRICAO_ID
FROM F2E010
WHERE D_E_L_E_T_ = ' ' AND (F2E_IDTRIB BETWEEN '000060' AND '000070' OR F2E_TRIB LIKE 'CBS%' OR F2E_TRIB LIKE 'IBS%'
      OR F2E_TRIB LIKE 'IS%')
ORDER BY F2E_FILIAL, F2E_IDTRIB, F2E_TRIB;

-- R2) Valores do periodo por tributo, saidas (SD2) e entradas (SD1), como a centralizacao soma.
--     Compare a coluna VALOR_F2D com VALOR_CJ3: a centralizacao usa F2D_VALOR e a conferencia usa CJ3_VLTRIB
--     (o valor que vai no XML). Diferenca aparece quando ha diferimento (CJ3_VLDIFE).
SELECT F2D.F2D_TABELA, F2D.F2D_TRIB, F2E.F2E_IDTRIB, COUNT(*) AS QTD_ITENS,
       SUM(F2D.F2D_VALOR) AS VALOR_F2D, SUM(CJ3.CJ3_VLTRIB) AS VALOR_CJ3, SUM(CJ3.CJ3_VLDIFE) AS DIFERIDO_CJ3,
       SUM(CASE WHEN CJ3.CJ3_IDF2D IS NULL THEN 1 ELSE 0 END) AS SEM_CJ3
FROM F2D010 F2D
LEFT JOIN F2E010 F2E ON F2E.F2E_TRIB = F2D.F2D_TRIB AND F2E.D_E_L_E_T_ = ' '
LEFT JOIN CJ3010 CJ3 ON CJ3.CJ3_IDF2D = F2D.F2D_ID AND CJ3.CJ3_DTEXCL = ' ' AND CJ3.D_E_L_E_T_ = ' '
LEFT JOIN SD2010 D2 ON F2D.F2D_TABELA = 'SD2' AND D2.D2_IDTRIB = F2D.F2D_IDREL AND D2.D_E_L_E_T_ = ' '
LEFT JOIN SD1010 D1 ON F2D.F2D_TABELA = 'SD1' AND D1.D1_IDTRIB = F2D.F2D_IDREL AND D1.D_E_L_E_T_ = ' '
WHERE F2D.D_E_L_E_T_ = ' ' AND F2D.F2D_DTEXCL = ' ' AND F2D.F2D_FILIAL = @FILIAL
  AND F2D.F2D_TABELA IN ('SD2', 'SD1')
  AND (D2.D2_EMISSAO BETWEEN @DE AND @ATE OR D1.D1_DTDIGIT BETWEEN @DE AND @ATE)
GROUP BY F2D.F2D_TABELA, F2D.F2D_TRIB, F2E.F2E_IDTRIB
ORDER BY F2D.F2D_TABELA, F2E.F2E_IDTRIB;

-- R3) Mais de uma escrituracao (CJ3) para o mesmo tributo calculado (F2D)? A conferencia usa a primeira.
--     Esperado: nenhuma linha.
SELECT TOP 20 CJ3.CJ3_IDF2D, COUNT(*) AS QTD, MIN(CJ3.CJ3_NLIVRO) AS LIVRO_MIN, MAX(CJ3.CJ3_NLIVRO) AS LIVRO_MAX
FROM CJ3010 CJ3
WHERE CJ3.D_E_L_E_T_ = ' ' AND CJ3.CJ3_DTEXCL = ' ' AND CJ3.CJ3_FILIAL = @FILIAL
GROUP BY CJ3.CJ3_IDF2D
HAVING COUNT(*) > 1;

-- R4) Amostra da conferencia: itens de 5 notas de saida com CST e classificacao (cClassTrib = CST + CCT).
--     Confira se CJ3_CST + CJ3_CCT forma o cClassTrib de 6 digitos que sai no XML (ex.: 000 + 001 = 000001).
SELECT TOP 60 D2.D2_DOC, D2.D2_SERIE, D2.D2_EMISSAO, D2.D2_ITEM, B1.B1_POSIPI AS NCM, F2D.F2D_TRIB, F2E.F2E_IDTRIB,
       F2D.F2D_BASE, F2D.F2D_ALIQ, F2D.F2D_VALOR, CJ3.CJ3_CST, CJ3.CJ3_CCT, CJ3.CJ3_VLTRIB, CJ3.CJ3_ALIQOR,
       CJ3.CJ3_PREDAL, CJ3.CJ3_PEDIFE, CJ3.CJ3_INDOP
FROM SD2010 D2
INNER JOIN F2D010 F2D ON F2D.F2D_TABELA = 'SD2' AND F2D.F2D_IDREL = D2.D2_IDTRIB AND F2D.F2D_DTEXCL = ' '
      AND F2D.D_E_L_E_T_ = ' '
INNER JOIN F2E010 F2E ON F2E.F2E_TRIB = F2D.F2D_TRIB AND F2E.F2E_IDTRIB IN ('000060', '000061', '000062')
      AND F2E.D_E_L_E_T_ = ' '
LEFT JOIN SB1010 B1 ON B1.B1_COD = D2.D2_COD AND B1.D_E_L_E_T_ = ' '
LEFT JOIN CJ3010 CJ3 ON CJ3.CJ3_IDF2D = F2D.F2D_ID AND CJ3.CJ3_DTEXCL = ' ' AND CJ3.D_E_L_E_T_ = ' '
WHERE D2.D_E_L_E_T_ = ' ' AND D2.D2_FILIAL = @FILIAL AND D2.D2_EMISSAO BETWEEN @DE AND @ATE
  AND D2.D2_DOC IN (SELECT TOP 5 X.D2_DOC FROM SD2010 X
                    WHERE X.D_E_L_E_T_ = ' ' AND X.D2_FILIAL = @FILIAL AND X.D2_EMISSAO BETWEEN @DE AND @ATE
                      AND X.D2_IDTRIB <> ' '
                    GROUP BY X.D2_DOC ORDER BY MAX(X.D2_EMISSAO) DESC)
ORDER BY D2.D2_DOC, D2.D2_ITEM, F2E.F2E_IDTRIB;

-- R5) CSTs usados nas saidas do periodo: confira o parametro MV_CSTGXML (CSTs que geram o grupo gIBSCBS no XML).
--     Padrao do fonte TOTVS: 000/200/210/220/510/550/830. Pela calculadora da Receita (dez/2026) tambem geram o
--     grupo os CSTs 010, 011, 221, 222 e 515; um CST usado aqui e fora do parametro sai sem gIBSCBS (rejeicao 1022).
SELECT CJ3.CJ3_CST, CJ3.CJ3_CCT, COUNT(*) AS QTD
FROM CJ3010 CJ3
INNER JOIN F2D010 F2D ON F2D.F2D_ID = CJ3.CJ3_IDF2D AND F2D.F2D_TABELA = 'SD2' AND F2D.D_E_L_E_T_ = ' '
INNER JOIN SD2010 D2 ON D2.D2_IDTRIB = F2D.F2D_IDREL AND D2.D_E_L_E_T_ = ' '
WHERE CJ3.D_E_L_E_T_ = ' ' AND CJ3.CJ3_DTEXCL = ' ' AND CJ3.CJ3_FILIAL = @FILIAL
  AND D2.D2_EMISSAO BETWEEN @DE AND @ATE
GROUP BY CJ3.CJ3_CST, CJ3.CJ3_CCT
ORDER BY CJ3.CJ3_CST, CJ3.CJ3_CCT;

SELECT X6_FIL, X6_VAR, RTRIM(X6_CONTEUD) AS CONTEUDO
FROM SX6010
WHERE D_E_L_E_T_ = ' ' AND X6_VAR IN ('MV_CSTGXML', 'MV_VIGNTNF', 'MV_TPRGIBS', 'MV_TDRTCURL');

-- R6) Municipio da filial (vai para a calculadora): M0_CODMUN deve ter os 7 digitos do IBGE.
--     Se a tabela SYS_COMPANY nao existir no seu ambiente, pule esta consulta.
SELECT M0_CODIGO, M0_CODFIL, M0_CODMUN, M0_ESTENT
FROM SYS_COMPANY
WHERE D_E_L_E_T_ = ' ' AND M0_CODFIL = @FILIAL;
