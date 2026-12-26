# ML Documentation

`backend/app/ml/train.py` trains a classifier on a labelled CSV file with a `url` or
`text` column. The bundled model uses features of the address and Logistic
Regression. The split is 70/15/15 with a fixed seed; precision, recall, F1, ROC-AUC,
and the confusion matrix come from the test part. The dataset is not bundled.

Training also writes `backend/app/data/url_model.json`: the same weights as plain
numbers, so that the application gives the same estimate without Python. A test
compares both.

## Why only the site address is scored

In PhiUSIIL every legitimate address is a home page. The model therefore learned
that any path means phishing: it called 40 of 40 well-known sites phishing when a
path was present, and none of them without one. Inference now removes the path and
the query first, which keeps the input inside the data the model knows.

The estimate complements the rules and never changes the verdict. See the
[model card](ML_MODEL_CARD.md).
