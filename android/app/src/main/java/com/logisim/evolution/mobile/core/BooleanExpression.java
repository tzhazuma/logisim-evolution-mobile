package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.BitSet;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Generates a readable sum-of-products (SOP) Boolean expression for one single-bit truth-table
 * output column.
 *
 * <p>The expression language is {@code 0}, {@code 1}, the input names, {@code ¬} (NOT), {@code ·}
 * (AND) and {@code +} (OR). Precedence is {@code ¬} &gt; {@code ·} &gt; {@code +}; product terms
 * are literals joined by {@code ·} and are never wrapped in parentheses, sums are top level.
 * Inputs are emitted in the truth-table's column order.
 *
 * <p>An expression is produced only when every row of the column is a definite {@code 0} or
 * {@code 1}. Any {@code X} or {@code E} makes the column unavailable: unknown values are never
 * treated as don't-cares.
 *
 * <p>Minimisation uses Quine-McCluskey prime implicants followed by exact cover selection: all
 * essential prime implicants are selected first, then a branch-and-bound search finds a minimum
 * remaining cover (fewest product terms, then fewest literals). When the input exceeds
 * {@link #MAX_PAIR_CHECKS} pair checks, {@link #MAX_IMPLICANTS} implicants, {@link #MAX_WORK}
 * coverage checks or {@link #MAX_COVER_NODES} search nodes, generation falls back to the
 * unminimised canonical SOP (one full minterm per row with a {@code 1}); the result then reports
 * {@link Result#isMinimized()} as {@code false}.
 */
public final class BooleanExpression {

    public static final int MAX_INPUTS = TruthTable.MAX_INPUTS;

    /** Maximum number of implicant pairs checked before falling back to canonical SOP. */
    public static final int MAX_PAIR_CHECKS = 2_000_000;

    /** Maximum number of implicants kept at any Quine-McCluskey level. */
    public static final int MAX_IMPLICANTS = 2048;

    /** Maximum branch-and-bound nodes for the exact remaining-cover search. */
    public static final int MAX_COVER_NODES = 200_000;

    /** Maximum coverage checks allowed before falling back to canonical SOP. */
    public static final long MAX_WORK = 4_000_000L;

    private BooleanExpression() {
    }

    /** How the expression was obtained. */
    public enum Method {
        /** Constant output: {@code 0} or {@code 1}. */
        CONSTANT,
        /** Minimised with Quine-McCluskey and exact cover. */
        QUINE_MCCLUSKEY,
        /** Canonical minterm SOP because the minimiser hit a complexity limit. */
        CANONICAL_FALLBACK,
        /** Column contains at least one {@code X} or {@code E}. */
        UNAVAILABLE
    }

    /** Result for one output column. Immutable. */
    public static final class Result {

        private final String outputName;
        private final Method method;
        private final String expression;
        private final String message;
        private final int mintermCount;
        private final int unknownCount;
        private final int errorCount;
        private final int termCount;
        private final int literalCount;

        private Result(String outputName, Method method, String expression, String message,
                int mintermCount, int unknownCount, int errorCount, int termCount,
                int literalCount) {
            this.outputName = outputName;
            this.method = method;
            this.expression = expression;
            this.message = message;
            this.mintermCount = mintermCount;
            this.unknownCount = unknownCount;
            this.errorCount = errorCount;
            this.termCount = termCount;
            this.literalCount = literalCount;
        }

        /** Output column name, or the caller-supplied name for a hand-built column. */
        public String outputName() {
            return outputName;
        }

        public Method method() {
            return method;
        }

        /** True when an expression is available (no {@code X}/{@code E} in the column). */
        public boolean isAvailable() {
            return method != Method.UNAVAILABLE;
        }

        /** True only when the expression is exact and was proved minimal (or is a constant). */
        public boolean isMinimized() {
            return method == Method.CONSTANT || method == Method.QUINE_MCCLUSKEY;
        }

        /**
         * SOP text, or {@code null} when {@link #isAvailable()} is false. Constants are
         * {@code "0"} and {@code "1"}.
         */
        public String expression() {
            return expression;
        }

        /** Explanation for unavailable columns; {@code null} when available. */
        public String message() {
            return message;
        }

        /** Number of rows where the output is {@code 1}. */
        public int mintermCount() {
            return mintermCount;
        }

        /** Number of {@code X} rows in the column. */
        public int unknownCount() {
            return unknownCount;
        }

        /** Number of {@code E} rows in the column. */
        public int errorCount() {
            return errorCount;
        }

        /** Number of product terms in the final expression; 0 for constants/unavailable. */
        public int termCount() {
            return termCount;
        }

        /** Number of literals in the final expression; 0 for constants/unavailable. */
        public int literalCount() {
            return literalCount;
        }

        /** Short label suitable for display next to the output name. */
        public String statusLabel() {
            return switch (method) {
                case CONSTANT -> "常量";
                case QUINE_MCCLUSKEY -> "已最小化（Quine-McCluskey）";
                case CANONICAL_FALLBACK -> "未最小化（达到复杂度上限，使用正则 SOP）";
                case UNAVAILABLE -> "无法生成";
            };
        }

        /** One-line display: {@code NAME = EXPR  [status]} or {@code NAME: 无法生成 (...)}. */
        public String displayText() {
            if (!isAvailable()) {
                return outputName + ": 无法生成（" + message + "）";
            }
            return outputName + " = " + expression + "  [" + statusLabel() + "]";
        }

        @Override
        public String toString() {
            return displayText();
        }
    }

    private static final class Term {
        final int mask;
        final int value;

        Term(int mask, int value) {
            this.mask = mask;
            this.value = value;
        }

        int key() {
            return (mask << MAX_INPUTS) | value;
        }
    }

    private static final class Abort extends RuntimeException {
        Abort() {
            super(null, null, false, false);
        }
    }

    /** Generates expressions for every output column, in table column order. */
    public static List<Result> generateAll(TruthTable table) {
        Objects.requireNonNull(table, "table must not be null");
        final List<Result> results = new ArrayList<>(table.outputNames().size());
        for (int output = 0; output < table.outputNames().size(); output++) {
            results.add(generate(table, output));
        }
        return List.copyOf(results);
    }

    /** Generates the expression for one output column of {@code table}. */
    public static Result generate(TruthTable table, int outputIndex) {
        Objects.requireNonNull(table, "table must not be null");
        if (outputIndex < 0 || outputIndex >= table.outputNames().size()) {
            throw new IllegalArgumentException("output index out of range: " + outputIndex);
        }
        final List<Value> column = new ArrayList<>(table.size());
        for (final TruthTable.Row row : table.rows()) {
            column.add(row.output(outputIndex));
        }
        return generate(table.outputNames().get(outputIndex), table.inputNames(), column);
    }

    /**
     * Generates the expression for a hand-built single-bit column.
     *
     * @param outputName display name of the output column
     * @param inputNames input names in truth-table column order (first input is most significant)
     * @param column one {@link Value} per row in truth-table row order; each value must be
     *     single-bit
     */
    public static Result generate(String outputName, List<String> inputNames, List<Value> column) {
        Objects.requireNonNull(outputName, "outputName must not be null");
        if (inputNames == null || inputNames.isEmpty()) {
            throw new IllegalArgumentException("at least one input name is required");
        }
        if (inputNames.size() > MAX_INPUTS) {
            throw new IllegalArgumentException(
                    "at most " + MAX_INPUTS + " inputs are supported: " + inputNames.size());
        }
        final Set<String> seen = new HashSet<>();
        for (final String name : inputNames) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("input names must not be blank");
            }
            if (!seen.add(name)) {
                throw new IllegalArgumentException("duplicate input name: " + name);
            }
        }
        if (column == null) {
            throw new IllegalArgumentException("column must not be null");
        }
        final int n = inputNames.size();
        final int expectedRows = 1 << n;
        if (column.size() != expectedRows) {
            throw new IllegalArgumentException(
                    "column must have " + expectedRows + " rows, got " + column.size());
        }

        int unknown = 0;
        int error = 0;
        final List<Integer> minterms = new ArrayList<>();
        for (int row = 0; row < column.size(); row++) {
            final Value value = Objects.requireNonNull(column.get(row),
                    "column must not contain null values");
            if (value.width() != 1) {
                throw new IllegalArgumentException(
                        "column row " + row + " must be a single-bit value: " + value);
            }
            final Value.Signal signal = value.get(0);
            switch (signal) {
                case TRUE -> minterms.add(row);
                case FALSE -> {
                }
                case UNKNOWN -> unknown++;
                case ERROR -> error++;
            }
        }
        if (unknown > 0 || error > 0) {
            final StringBuilder detail = new StringBuilder();
            if (unknown > 0) {
                detail.append(unknown).append(" 行 X");
            }
            if (error > 0) {
                if (detail.length() > 0) {
                    detail.append("，");
                }
                detail.append(error).append(" 行 E");
            }
            detail.append("；不作无关项近似");
            return new Result(outputName, Method.UNAVAILABLE, null, detail.toString(), 0,
                    unknown, error, 0, 0);
        }

        if (minterms.isEmpty()) {
            return new Result(outputName, Method.CONSTANT, "0", null, 0, 0, 0, 0, 0);
        }
        if (minterms.size() == expectedRows) {
            return new Result(outputName, Method.CONSTANT, "1", null, minterms.size(), 0, 0,
                    0, 0);
        }

        final List<String> inputs = List.copyOf(inputNames);
        final int mintermCount = minterms.size();
        try {
            final List<Term> primes = primeImplicants(n, minterms);
            final List<Term> selected = selectCover(n, minterms, primes);
            selected.sort(termOrder(n));
            final String expression = formatSop(inputs, selected);
            int literalCount = 0;
            for (final Term term : selected) {
                literalCount += Integer.bitCount(term.mask);
            }
            return new Result(outputName, Method.QUINE_MCCLUSKEY, expression, null,
                    mintermCount, 0, 0, selected.size(), literalCount);
        } catch (Abort aborted) {
            final String expression = canonicalSop(inputs, minterms);
            return new Result(outputName, Method.CANONICAL_FALLBACK, expression, null,
                    mintermCount, 0, 0, mintermCount, mintermCount * n);
        }
    }

    private static List<Term> primeImplicants(int n, List<Integer> minterms) {
        final int fullMask = (1 << n) - 1;
        final Set<Integer> initialKeys = new HashSet<>();
        final List<Term> current = new ArrayList<>(minterms.size());
        for (final int minterm : minterms) {
            final Term term = new Term(fullMask, minterm);
            if (initialKeys.add(term.key())) {
                current.add(term);
            }
        }
        final List<Term> primes = new ArrayList<>();
        long pairChecks = 0;
        while (!current.isEmpty()) {
            final List<Term> next = new ArrayList<>();
            final Set<Integer> nextKeys = new HashSet<>();
            final boolean[] used = new boolean[current.size()];
            for (int i = 0; i < current.size(); i++) {
                final Term a = current.get(i);
                for (int j = i + 1; j < current.size(); j++) {
                    if (++pairChecks > MAX_PAIR_CHECKS) {
                        throw new Abort();
                    }
                    final Term b = current.get(j);
                    if (a.mask != b.mask) {
                        continue;
                    }
                    final int diff = a.value ^ b.value;
                    if (diff != 0 && (diff & (diff - 1)) == 0) {
                        used[i] = true;
                        used[j] = true;
                        final Term combined = new Term(a.mask & ~diff, a.value & ~diff);
                        if (nextKeys.add(combined.key())) {
                            if (next.size() + primes.size() > MAX_IMPLICANTS) {
                                throw new Abort();
                            }
                            next.add(combined);
                        }
                    }
                }
            }
            for (int i = 0; i < current.size(); i++) {
                if (!used[i]) {
                    primes.add(current.get(i));
                    if (primes.size() > MAX_IMPLICANTS) {
                        throw new Abort();
                    }
                }
            }
            current.clear();
            current.addAll(next);
        }
        return primes;
    }

    private static List<Term> selectCover(int n, List<Integer> minterms, List<Term> primes) {
        final int primeCount = primes.size();
        final int mintermCount = minterms.size();
        final BitSet[] coverage = new BitSet[primeCount];
        long work = 0;
        for (int p = 0; p < primeCount; p++) {
            final Term term = primes.get(p);
            final BitSet covered = new BitSet(mintermCount);
            for (int i = 0; i < mintermCount; i++) {
                if ((minterms.get(i) & term.mask) == term.value) {
                    covered.set(i);
                }
            }
            if (++work > MAX_WORK) {
                throw new Abort();
            }
            coverage[p] = covered;
        }

        final BitSet essential = new BitSet(primeCount);
        final BitSet coveredByEssential = new BitSet(mintermCount);
        for (int i = 0; i < mintermCount; i++) {
            int found = -1;
            int count = 0;
            for (int p = 0; p < primeCount; p++) {
                if (coverage[p].get(i)) {
                    found = p;
                    count++;
                }
            }
            if (count == 1) {
                essential.set(found);
                coveredByEssential.or(coverage[found]);
            }
        }
        final List<Term> selected = new ArrayList<>();
        for (int p = essential.nextSetBit(0); p >= 0; p = essential.nextSetBit(p + 1)) {
            selected.add(primes.get(p));
        }
        final BitSet remaining = new BitSet(mintermCount);
        remaining.set(0, mintermCount);
        remaining.andNot(coveredByEssential);
        if (remaining.isEmpty()) {
            return selected;
        }

        final List<Integer> candidateList = new ArrayList<>();
        for (int p = 0; p < primeCount; p++) {
            if (!essential.get(p) && coverage[p].intersects(remaining)) {
                candidateList.add(p);
            }
        }
        final Comparator<Term> orderTerms = termOrder(n);
        candidateList.sort((a, b) -> {
            final int cmp = orderTerms.compare(primes.get(a), primes.get(b));
            return cmp != 0 ? cmp : Integer.compare(a, b);
        });
        final int candidateCount = candidateList.size();
        final Term[] candidateTerms = new Term[candidateCount];
        final BitSet[] candidateCoverage = new BitSet[candidateCount];
        final int[] candidateLiterals = new int[candidateCount];
        for (int i = 0; i < candidateCount; i++) {
            final int p = candidateList.get(i);
            candidateTerms[i] = primes.get(p);
            candidateCoverage[i] = coverage[p];
            candidateLiterals[i] = Integer.bitCount(candidateTerms[i].mask);
        }
        final int[] minCandidates = new int[mintermCount];
        for (int i = remaining.nextSetBit(0); i >= 0; i = remaining.nextSetBit(i + 1)) {
            int count = 0;
            for (int c = 0; c < candidateCount; c++) {
                if (candidateCoverage[c].get(i)) {
                    count++;
                }
            }
            if (count == 0) {
                throw new Abort();
            }
            minCandidates[i] = count;
        }
        final int[] order = new int[candidateCount];
        for (int i = 0; i < candidateCount; i++) {
            order[i] = i;
        }
        for (int i = 1; i < candidateCount; i++) {
            final int value = order[i];
            int j = i - 1;
            while (j >= 0 && (candidateLiterals[order[j]] > candidateLiterals[value]
                    || (candidateLiterals[order[j]] == candidateLiterals[value]
                            && order[j] > value))) {
                order[j + 1] = order[j];
                j--;
            }
            order[j + 1] = value;
        }

        final Search search = new Search(candidateCoverage, candidateLiterals, minCandidates,
                remaining);
        search.run(order);
        if (search.aborted || search.bestPicks == null) {
            throw new Abort();
        }
        for (final int pick : search.bestPicks) {
            selected.add(candidateTerms[pick]);
        }
        return selected;
    }

    private static final class Search {
        private final BitSet[] coverage;
        private final int[] literals;
        private final int[] minCandidates;
        private final BitSet startRemaining;

        int bestTerms = Integer.MAX_VALUE;
        int bestLiterals = Integer.MAX_VALUE;
        int[] bestPicks;
        boolean aborted;
        int nodes;

        Search(BitSet[] coverage, int[] literals, int[] minCandidates, BitSet startRemaining) {
            this.coverage = coverage;
            this.literals = literals;
            this.minCandidates = minCandidates;
            this.startRemaining = startRemaining;
        }

        void run(int[] order) {
            final BitSet uncovered = (BitSet) startRemaining.clone();
            final int[] picks = new int[order.length];
            search(uncovered, picks, 0, 0, order);
        }

        private void search(BitSet uncovered, int[] picks, int depth, int literalCount,
                int[] order) {
            if (aborted) {
                return;
            }
            if (uncovered.isEmpty()) {
                if (depth < bestTerms || (depth == bestTerms && literalCount < bestLiterals)) {
                    bestTerms = depth;
                    bestLiterals = literalCount;
                    bestPicks = Arrays.copyOf(picks, depth);
                }
                return;
            }
            if (depth + 1 > bestTerms) {
                return;
            }
            if (depth + 1 == bestTerms) {
                int minLiteral = Integer.MAX_VALUE;
                for (final int c : order) {
                    if (coverage[c].intersects(uncovered)) {
                        minLiteral = Math.min(minLiteral, literals[c]);
                    }
                }
                if (minLiteral == Integer.MAX_VALUE || literalCount + minLiteral > bestLiterals) {
                    return;
                }
            }
            if (++nodes > MAX_COVER_NODES) {
                aborted = true;
                return;
            }
            int pivot = -1;
            int pivotCount = Integer.MAX_VALUE;
            for (int i = uncovered.nextSetBit(0); i >= 0; i = uncovered.nextSetBit(i + 1)) {
                final int count = minCandidates[i];
                if (count < pivotCount) {
                    pivotCount = count;
                    pivot = i;
                    if (count == 1) {
                        break;
                    }
                }
            }
            if (pivot < 0) {
                return;
            }
            for (final int pick : order) {
                if (!coverage[pick].get(pivot)) {
                    continue;
                }
                final BitSet next = (BitSet) uncovered.clone();
                next.andNot(coverage[pick]);
                picks[depth] = pick;
                search(next, picks, depth + 1, literalCount + literals[pick], order);
                if (aborted) {
                    return;
                }
            }
        }
    }

    /**
     * Canonical SOP term order: compare literals in input-column order, preferring that a term
     * has a literal at the earliest differing input and, for the same input, a negated literal
     * before a positive one. This keeps output stable and aligned with the input order.
     */
    private static Comparator<Term> termOrder(int n) {
        return (a, b) -> {
            for (int i = 0; i < n; i++) {
                final int bit = 1 << (n - 1 - i);
                final boolean inA = (a.mask & bit) != 0;
                final boolean inB = (b.mask & bit) != 0;
                if (inA != inB) {
                    return inA ? -1 : 1;
                }
                if (inA) {
                    final boolean negA = (a.value & bit) == 0;
                    final boolean negB = (b.value & bit) == 0;
                    if (negA != negB) {
                        return negA ? -1 : 1;
                    }
                }
            }
            return 0;
        };
    }

    private static String formatSop(List<String> inputNames, List<Term> terms) {
        final StringBuilder builder = new StringBuilder();
        for (int index = 0; index < terms.size(); index++) {
            if (index > 0) {
                builder.append(" + ");
            }
            appendTerm(builder, inputNames, terms.get(index));
        }
        return builder.toString();
    }

    private static String canonicalSop(List<String> inputNames, List<Integer> minterms) {
        final int n = inputNames.size();
        final int fullMask = (1 << n) - 1;
        final StringBuilder builder = new StringBuilder();
        for (int index = 0; index < minterms.size(); index++) {
            if (index > 0) {
                builder.append(" + ");
            }
            appendTerm(builder, inputNames, new Term(fullMask, minterms.get(index)));
        }
        return builder.toString();
    }

    private static void appendTerm(StringBuilder builder, List<String> inputNames, Term term) {
        final int n = inputNames.size();
        boolean first = true;
        for (int i = 0; i < n; i++) {
            final int bit = 1 << (n - 1 - i);
            if ((term.mask & bit) == 0) {
                continue;
            }
            if (!first) {
                builder.append('·');
            }
            if ((term.value & bit) == 0) {
                builder.append('¬');
            }
            builder.append(inputNames.get(i));
            first = false;
        }
        if (first) {
            builder.append('1');
        }
    }
}
