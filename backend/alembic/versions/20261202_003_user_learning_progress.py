"""Store learning progress per user."""

from alembic import op
from sqlalchemy import inspect
import sqlalchemy as sa

revision = "20261202_003"
down_revision = "20261202_002"
branch_labels = None
depends_on = None

_TABLE = "user_learning_progress"
_EXPECTED_COLUMNS = {
    "user_id": ("VARCHAR(36)", True),
    "completed_lessons": ("JSON", True),
    "quiz_results": ("JSON", True),
    "updated_at": ("DATETIME", True),
}
_EXPECTED_FOREIGN_KEY = (
    "user_learning_progress",
    "user_id",
    "users",
    "id",
    "NO ACTION",
    "NO ACTION",
    "NONE",
)


def _existing_schema_differences(connection) -> tuple[list[str], dict]:
    inspector = inspect(connection)
    columns = inspector.get_columns(_TABLE)
    actual_columns = {column["name"]: column for column in columns}
    differences: list[str] = []
    missing_columns = sorted(set(_EXPECTED_COLUMNS) - set(actual_columns))
    extra_columns = sorted(set(actual_columns) - set(_EXPECTED_COLUMNS))
    if missing_columns:
        differences.append("missing columns: " + ", ".join(missing_columns))
    if extra_columns:
        differences.append("unexpected columns: " + ", ".join(extra_columns))

    column_details = {}
    for name, column in actual_columns.items():
        column_details[name] = {
            "type": str(column["type"]).upper(),
            "nullable": bool(column["nullable"]),
            "default": column.get("default"),
        }
        expected = _EXPECTED_COLUMNS.get(name)
        if expected is None:
            continue
        expected_type, expected_not_null = expected
        actual_type = str(column["type"]).upper()
        if actual_type != expected_type:
            differences.append(
                f"column {name} has type {actual_type}; expected {expected_type}"
            )
        if bool(column["nullable"]) == expected_not_null:
            differences.append(
                f"column {name} nullable={column['nullable']}; "
                f"expected nullable={not expected_not_null}"
            )
        if column.get("default") is not None:
            differences.append(
                f"column {name} has default {column['default']!r}; expected none"
            )

    primary_key = inspector.get_pk_constraint(_TABLE).get(
        "constrained_columns", []
    )
    if primary_key != ["user_id"]:
        differences.append(
            f"primary key is {primary_key!r}; expected ['user_id']"
        )

    foreign_keys = []
    for foreign_key in inspector.get_foreign_keys(_TABLE):
        options = foreign_key.get("options") or {}
        foreign_keys.append(
            (
                _TABLE,
                (foreign_key.get("constrained_columns") or [None])[0],
                foreign_key.get("referred_table"),
                (foreign_key.get("referred_columns") or [None])[0],
                str(options.get("onupdate", "NO ACTION")).upper(),
                str(options.get("ondelete", "NO ACTION")).upper(),
                "NONE",
            )
        )
    if foreign_keys != [_EXPECTED_FOREIGN_KEY]:
        differences.append(
            f"foreign keys are {foreign_keys!r}; expected "
            f"{[_EXPECTED_FOREIGN_KEY]!r}"
        )

    indexes = inspector.get_indexes(_TABLE)
    unique_constraints = inspector.get_unique_constraints(_TABLE)
    check_constraints = inspector.get_check_constraints(_TABLE)
    if indexes:
        differences.append(f"unexpected indexes: {indexes!r}")
    if unique_constraints:
        differences.append(
            f"unexpected unique constraints: {unique_constraints!r}"
        )
    if check_constraints:
        differences.append(
            f"unexpected check constraints: {check_constraints!r}"
        )

    if not inspector.has_table("users"):
        differences.append(
            "referenced users table is missing"
        )
    else:
        users_columns = {
            column["name"]: column for column in inspector.get_columns("users")
        }
        users_primary_key = inspector.get_pk_constraint("users").get(
            "constrained_columns", []
        )
        users_id = users_columns.get("id")
        if users_id is None or users_primary_key != ["id"]:
            differences.append(
                "referenced users.id column is missing or is not the users "
                "primary key"
            )
        elif str(users_id["type"]).upper() != "VARCHAR(36)":
            differences.append(
                f"referenced users.id has type {str(users_id['type']).upper()}; "
                "expected VARCHAR(36)"
            )

    actual_schema = {
        "columns": column_details,
        "primary_key": primary_key,
        "foreign_keys": foreign_keys,
        "indexes": indexes,
        "unique_constraints": unique_constraints,
        "check_constraints": check_constraints,
    }
    return differences, actual_schema


def upgrade() -> None:
    connection = op.get_bind()
    inspector = inspect(connection)
    if not inspector.has_table(_TABLE):
        op.create_table(
            _TABLE,
            sa.Column(
                "user_id",
                sa.String(length=36),
                sa.ForeignKey("users.id"),
                primary_key=True,
                nullable=False,
            ),
            sa.Column("completed_lessons", sa.JSON(), nullable=False),
            sa.Column("quiz_results", sa.JSON(), nullable=False),
            sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        )
        return

    differences, actual_schema = _existing_schema_differences(connection)
    if differences:
        expected_schema = {
            "columns": {
                name: {"type": column_type, "nullable": not not_null, "default": None}
                for name, (column_type, not_null) in _EXPECTED_COLUMNS.items()
            },
            "primary_key": ["user_id"],
            "foreign_keys": [_EXPECTED_FOREIGN_KEY],
            "indexes": [],
            "unique_constraints": [],
            "check_constraints": [],
        }
        raise RuntimeError(
            "Refusing to reconcile user_learning_progress because its schema "
            "does not match migration 20261202_003. "
            + "; ".join(differences)
            + f". Expected schema: {expected_schema!r}. "
            + f"Actual schema: {actual_schema!r}. "
            "No table or row was modified; prepare a compatible, data-preserving "
            "schema migration before retrying."
        )


def downgrade() -> None:
    op.drop_table(_TABLE)
