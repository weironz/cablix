-- Cablix PostgreSQL 17+ 初始化必需扩展
-- 1. btree_gist: 支持在机柜 U 位防重叠约束中组合 UUID/Enum 等值 (=) 与 int4range 区间重叠 (&&) GiST 排除约束
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- 2. ltree: 支持 Region -> Site -> Location 物理空间层级树的单次索引扫描与子树聚合统计
CREATE EXTENSION IF NOT EXISTS ltree;
